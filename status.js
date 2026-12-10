import {
  supabase, escapeHtml, formatDate, formatDay,
  PROVIDER_TYPE_LABELS, APPLICATION_STATUS_LABELS, LICENSES_BUCKET
} from "./sb.js";

const $ = (id) => document.getElementById(id);

const NEXT_STEP = {
  pending: "طلبك وصل وهو قيد المراجعة. لو ناقص حاجة هنكتبها لك هنا، وهتلاقي إشعار على نفس البريد.",
  approved: "تم اعتماد طلبك ونشر الملف. تقدر تدير المواعيد وطلبات المرضى من الصفحة الرئيسية.",
  rejected: "الطلب مرفوض. شوف الملاحظة اللي فوق، صحّح البيانات، وابعت الطلب تاني.",
  needs_info: "محتاجين توضيح منك قبل ما نكمل المراجعة. شوف الملاحظة اللي فوق وابعت الطلب تاني بعد التعديل."
};

function chip(status) {
  const label = APPLICATION_STATUS_LABELS[status] || status;
  return `<span class="chip status-${escapeHtml(status)}">${escapeHtml(label)}</span>`;
}

function resubmitButton() {
  return '<a class="primary" href="./index.html#providerApply" style="text-decoration:none;border-radius:11px;padding:9px 16px;display:inline-block">عدّل البيانات وابعت تاني</a>';
}

async function documentButton(path, label) {
  if (!path) return '<span class="err">مفيش صورة ترخيص مرفوعة</span>';
  const { data, error } = await supabase.storage.from(LICENSES_BUCKET).createSignedUrl(path, 300);
  if (error || !data?.signedUrl) return '<span class="hint">تم رفع صورة الترخيص (تعذر فتح معاينة دلوقتي)</span>';
  return `<a class="secondary" href="${escapeHtml(data.signedUrl)}" target="_blank" rel="noopener" style="text-decoration:none;border-radius:11px;padding:9px 16px;display:inline-block">${escapeHtml(label)}</a>`;
}

async function render() {
  const cards = $("statusCards");
  cards.innerHTML = '<p class="hint">جارٍ تحميل طلباتك...</p>';
  const { data: sessionData } = await supabase.auth.getSession();
  const user = sessionData?.session?.user;
  if (!user) return;

  const [applicationsResult, pharmaciesResult] = await Promise.all([
    supabase.from("provider_applications")
      .select("id,provider_type,display_name,status,admin_note,license_number,license_document_path,created_at,reviewed_at")
      .eq("user_id", user.id).order("created_at", { ascending: false }).limit(5),
    supabase.from("pharmacies")
      .select("id,name,is_verified,is_active,license_number,license_document_path,created_at,review_note")
      .eq("owner_user_id", user.id).order("created_at", { ascending: false }).limit(5)
  ]);

  const problems = [];
  if (applicationsResult.error) problems.push("تعذر تحميل طلبات الانضمام: " + applicationsResult.error.message);
  if (pharmaciesResult.error) problems.push("تعذر تحميل تسجيل الصيدليات: " + pharmaciesResult.error.message);

  const applications = applicationsResult.data || [];
  const pharmacies = pharmaciesResult.data || [];
  if (!applications.length && !pharmacies.length) {
    cards.innerHTML = `<div class="note">مفيش طلب مرتبط بحسابك لحد الآن. لو بعت طلب من بريد تاني، سجّل دخول بالبريد الصح.${problems.length ? '<br><span class="err">' + escapeHtml(problems.join(" — ")) + "</span>" : ""}</div>`;
    return;
  }

  const html = [];
  for (const a of applications) {
    const status = a.status || "pending";
    html.push(`
      <article class="card">
        <h3>${escapeHtml(a.display_name)} — ${escapeHtml(PROVIDER_TYPE_LABELS[a.provider_type] || "مقدم خدمة")}</h3>
        <p class="line">${chip(status)}</p>
        <p class="line"><strong>تاريخ الإرسال:</strong> ${escapeHtml(formatDate(a.created_at))}</p>
        ${a.reviewed_at ? `<p class="line"><strong>تاريخ المراجعة:</strong> ${escapeHtml(formatDay(a.reviewed_at))}</p>` : ""}
        <p class="line"><strong>رقم الترخيص:</strong> ${a.license_number ? escapeHtml(a.license_number) : '<span class="err">غير مذكور</span>'}</p>
        <p class="line"><strong>صورة الترخيص:</strong> ${await documentButton(a.license_document_path, "افتح الصورة اللي رفعتها")}</p>
        ${a.admin_note ? `<div class="note"><strong>ملاحظة المراجعة:</strong> ${escapeHtml(a.admin_note)}</div>` : ""}
        <p class="line">${escapeHtml(NEXT_STEP[status] || "")}</p>
        <div class="row">
          ${status === "approved" ? '<a class="primary" href="./index.html#doctorPortal" style="text-decoration:none;border-radius:11px;padding:9px 16px;display:inline-block">افتح لوحة الطبيب</a>' : ""}
          ${status === "rejected" || status === "needs_info" ? resubmitButton() : ""}
        </div>
      </article>`);
  }

  for (const p of pharmacies) {
    const status = p.is_active && p.is_verified ? "approved" : (p.review_note ? "rejected" : "pending");
    html.push(`
      <article class="card">
        <h3>${escapeHtml(p.name)} — صيدلية</h3>
        <p class="line">${chip(status)}</p>
        <p class="line"><strong>تاريخ الإرسال:</strong> ${escapeHtml(formatDate(p.created_at))}</p>
        <p class="line"><strong>رقم الترخيص:</strong> ${p.license_number ? escapeHtml(p.license_number) : '<span class="err">غير مذكور</span>'}</p>
        <p class="line"><strong>صورة الرخصة:</strong> ${await documentButton(p.license_document_path, "افتح الصورة اللي رفعتها")}</p>
        ${p.review_note ? `<div class="note"><strong>ملاحظة المراجعة:</strong> ${escapeHtml(p.review_note)}</div>` : ""}
        <p class="line">${escapeHtml(status === "approved"
          ? "صيدليتك مفعّلة وظاهرة في دليل الصيدليات. العملاء بيوصلوا لرقمك مباشرة."
          : status === "rejected"
            ? "التسجيل مرفوض. شوف الملاحظة، وصحّح البيانات من الصفحة الرئيسية."
            : "تسجيلك قيد المراجعة. هنراجع رقم الرخصة وصورتها قبل التفعيل.")}</p>
      </article>`);
  }
  if (problems.length) html.push(`<div class="note err">${escapeHtml(problems.join(" — "))}</div>`);
  cards.innerHTML = html.join("");
}

function showSignedIn(user) {
  const signedIn = !!user;
  $("statusAuth").hidden = signedIn;
  $("statusResults").hidden = !signedIn;
  if (signedIn) {
    $("statusEmailShown").textContent = user.email || "";
    void render();
  }
}

$("statusLoginForm")?.addEventListener("submit", async (event) => {
  event.preventDefault();
  const email = $("statusEmail").value.trim();
  const password = $("statusPassword").value;
  const button = $("statusLoginBtn");
  button.disabled = true;
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });
  button.disabled = false;
  if (error) {
    if (/confirm/i.test(error.message) || error.code === "email_not_confirmed") {
      $("statusConfirm").hidden = false;
      $("statusAuthMessage").textContent = "لازم تأكد بريدك الأول من الرسالة اللي بعتناها.";
    } else {
      $("statusAuthMessage").textContent = "تعذر تسجيل الدخول. راجع البريد وكلمة المرور.";
      $("statusAuthMessage").className = "err";
    }
    return;
  }
  $("statusAuthMessage").textContent = "";
  $("statusConfirm").hidden = true;
  showSignedIn(data.user);
});

$("statusResend")?.addEventListener("click", async () => {
  const email = $("statusEmail").value.trim();
  if (!email) { $("statusResendMessage").textContent = "اكتب بريدك فوق الأول."; return; }
  const { error } = await supabase.auth.resend({ type: "signup", email });
  $("statusResendMessage").textContent = error
    ? "تعذر إرسال الرابط دلوقتي. جرّب بعد شوية."
    : "بعتنا الرابط تاني. شوف مجلد الرسائل غير المرغوب فيها لو مش لاقيه.";
});

$("statusSignOut")?.addEventListener("click", async () => {
  await supabase.auth.signOut();
  showSignedIn(null);
  $("statusAuth").hidden = false;
});
$("statusRefresh")?.addEventListener("click", () => void render());

(async () => {
  try {
    const { data: { session } } = await supabase.auth.getSession();
    showSignedIn(session?.user || null);
  } catch {
    $("statusAuthMessage").textContent = "تعذر الاتصال بالسيرفر. حدّث الصفحة وحاول تاني.";
  }
})();

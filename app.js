import {
  supabase, escapeHtml, formatDate, normalizeLicenseNumber,
  LICENSES_BUCKET, MAX_LICENSE_BYTES, ALLOWED_LICENSE_TYPES,
  PROVIDER_TYPE_LABELS, APPLICATION_STATUS_LABELS
} from "./sb.js";

const $ = (id) => document.getElementById(id);

let authMode = "login";
let currentUser = null;
let adminBadgeTimer = null;

function status(message, isError = false) {
  const el = $("appStatus");
  if (!el) return;
  el.textContent = message;
  el.style.color = isError ? "#a12b2b" : "#145b43";
}

// Turns a Supabase error into something a non-technical person can act on.
function dbErrorHint(error, fallback) {
  const message = String(error?.message || "");
  if (/column .* does not exist|schema cache/i.test(message)) {
    return "السيرفر لسه محتاج تحديث قاعدة البيانات. اطلب من إدارة الموقع تشغيل ملف SQL الجديد (supabase/migrations/202612100001_provider_licensing_and_applicant_status.sql).";
  }
  if (/row-level security|permission denied/i.test(message)) {
    return "الحساب مش مسموح له بالخطوة دي. تأكد إنك مسجّل دخول، أو كلّم إدارة الموقع.";
  }
  return fallback;
}

// Sign-up and confirmation-email errors come back from Supabase in English. Say them in Arabic.
function authErrorHint(error, fallback) {
  const message = String(error?.message || "");
  const code = String(error?.code || "");
  if (code === "over_email_send_rate_limit" || /email rate limit|rate limit exceeded|too many requests/i.test(message)) {
    return "الحد المسموح من رسايل التأكيد للساعة اتملأ، فمش قادرين نبعت الرسالة دلوقتي. جرّب تاني بعد ساعة تقريبًا.";
  }
  if (/already registered|already exists|user_already_exists/i.test(message)) {
    return "البريد ده متسجل قبل كده. سجّل دخول بنفس البريد وكلمة المرور اللي اخترتها وقت التسجيل.";
  }
  if (/invalid email|email address.*invalid|validation_failed/i.test(message)) {
    return "اكتب بريد إلكتروني صحيح.";
  }
  if (/password/i.test(message) && /(least|short|weak|characters)/i.test(message)) {
    return "كلمة المرور قصيرة. استخدم ٦ حروف أو أرقام على الأقل.";
  }
  return fallback;
}

/* ------------------------------------------------------------------ *
 * Auth: tabs, login gate in front of the join forms, confirmation help
 * ------------------------------------------------------------------ */

function setAuthMode(mode) {
  authMode = mode;
  if ($("signupNameWrap")) $("signupNameWrap").hidden = mode !== "signup";
  if ($("authSubmit")) $("authSubmit").textContent = mode === "signup" ? "إنشاء حساب" : "تسجيل الدخول";
  if ($("authModeLogin")) $("authModeLogin").classList.toggle("active", mode === "login");
  if ($("authModeSignup")) $("authModeSignup").classList.toggle("active", mode === "signup");
  if ($("authPassword")) $("authPassword").setAttribute("autocomplete", mode === "signup" ? "new-password" : "current-password");
}

function scrollToAuth(mode = "login") {
  setAuthMode(mode);
  $("authPanel")?.scrollIntoView({ behavior: "smooth", block: "center" });
  setTimeout(() => $("authEmail")?.focus(), 400);
}

// The join forms are locked until there is a session, so nobody fills in ten
// fields and only then finds out they have to sign in.
function applyAuthGate(user) {
  const gates = [
    { form: $("providerApplicationForm"), gate: $("providerAuthGate"), note: $("providerSignedIn"), email: $("providerSignedInEmail"), lock: true },
    { form: $("pharmacyJoinForm"), gate: $("pharmacyAuthGate"), note: $("pharmacySignedIn"), email: $("pharmacySignedInEmail"), lock: true }
  ];
  gates.forEach((item) => {
    if (item.gate) item.gate.hidden = !!user;
    if (item.note) item.note.hidden = !user;
    if (item.email) item.email.textContent = user?.email || "";
    if (!item.form || !item.lock) return;
    item.form.querySelectorAll("input, select, textarea, button").forEach((el) => { el.disabled = !user; });
    item.form.classList.toggle("is-locked", !user);
  });
}

function renderSession(user) {
  currentUser = user;
  if ($("authForm")) $("authForm").hidden = !!user;
  if ($("signedInPanel")) $("signedInPanel").hidden = !user;
  if ($("signedInEmail")) $("signedInEmail").textContent = user?.email || "";
  applyAuthGate(user);
  if (!user) {
    if ($("adminReview")) $("adminReview").hidden = true;
    if ($("pharmacyReview")) $("pharmacyReview").hidden = true;
    if ($("patientBookings")) $("patientBookings").hidden = true;
    if ($("doctorPortal")) $("doctorPortal").hidden = true;
    if (adminBadgeTimer) { clearInterval(adminBadgeTimer); adminBadgeTimer = null; }
    return;
  }
  void loadAdminDashboard(user);
  void loadUserPortals(user);
}

function showConfirmNotice(email) {
  if (!$("confirmNotice")) return;
  $("confirmNotice").hidden = false;
  if ($("confirmEmail")) $("confirmEmail").textContent = email;
  if ($("resendFeedback")) $("resendFeedback").textContent = "";
  const button = $("resendConfirm");
  if (button) {
    button.onclick = async () => {
      button.disabled = true;
      const { error } = await supabase.auth.resend({ type: "signup", email, options: { emailRedirectTo: siteRedirectUrl() } });
      if ($("resendFeedback")) {
        $("resendFeedback").textContent = error
          ? authErrorHint(error, "تعذر إرسال الرابط دلوقتي. جرّب بعد شوية أو راجع مجلد الرسائل غير المرغوب فيها.")
          : "بعتنا الرابط تاني. لو مش لاقيها، شوف مجلد الرسائل غير المرغوب فيها.";
      }
      button.disabled = false;
    };
  }
  $("confirmNotice").scrollIntoView({ behavior: "smooth", block: "center" });
}

$("authModeLogin")?.addEventListener("click", () => setAuthMode("login"));
$("authModeSignup")?.addEventListener("click", () => setAuthMode("signup"));
$("gateLoginBtn")?.addEventListener("click", () => scrollToAuth("login"));
$("gateSignupBtn")?.addEventListener("click", () => scrollToAuth("signup"));
$("pharmacyGateLoginBtn")?.addEventListener("click", () => scrollToAuth("login"));
$("pharmacyGateSignupBtn")?.addEventListener("click", () => scrollToAuth("signup"));
$("providerSignOut")?.addEventListener("click", async () => {
  await supabase.auth.signOut();
  status("تم تسجيل الخروج.");
});

$("authForm")?.addEventListener("submit", async (event) => {
  event.preventDefault();
  const email = $("authEmail").value.trim();
  const password = $("authPassword").value;
  const button = $("authSubmit");
  button.disabled = true;
  if (authMode === "signup") {
    const fullName = $("authFullName").value.trim();
    if (fullName.length < 2) {
      status("اكتب الاسم بالكامل.", true);
      button.disabled = false;
      return;
    }
    const { data, error } = await supabase.auth.signUp({
      email, password, options: { data: { full_name: fullName }, emailRedirectTo: siteRedirectUrl() }
    });
    if (error) {
      status(authErrorHint(error, "تعذر إنشاء الحساب. راجع البريد وكلمة المرور، وجرّب تاني."), true);
    } else if (data.session) {
      renderSession(data.user);
      status("تم إنشاء الحساب وتسجيل الدخول. كمّل طلبك من النموذج.");
      if ($("confirmNotice")) $("confirmNotice").hidden = true;
      if (location.hash) document.querySelector(location.hash)?.scrollIntoView({ behavior: "smooth" });
    } else {
      // Email confirmation is on: the applicant is not signed in yet.
      status("تم إنشاء الحساب، وفاضل تأكيد البريد.");
      showConfirmNotice(email);
    }
  } else {
    const { data, error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) {
      if (/confirm/i.test(error.message) || error.code === "email_not_confirmed") {
        status("لازم تأكد بريدك الأول من الرسالة اللي بعتناها.", true);
        showConfirmNotice(email);
      } else {
        status("تعذر تسجيل الدخول. راجع البريد وكلمة المرور.", true);
      }
    } else {
      renderSession(data.user);
      status("تم تسجيل الدخول بنجاح.");
      if ($("confirmNotice")) $("confirmNotice").hidden = true;
      if (location.hash) {
        const target = document.querySelector(location.hash);
        if (target) setTimeout(() => target.scrollIntoView({ behavior: "smooth", block: "start" }), 200);
      }
    }
  }
  button.disabled = false;
});

$("signOut")?.addEventListener("click", async () => {
  const { error } = await supabase.auth.signOut();
  if (error) status("تعذر تسجيل الخروج.", true);
  else status("تم تسجيل الخروج.");
});

/* ------------------------------------------------------------------ *
 * Doctor directory and slots
 * ------------------------------------------------------------------ */

// A patient may only book into the next two weeks. The doctor can publish
// further ahead; the far end simply is not bookable yet, which keeps a stale
// published schedule from sending anyone to a closed clinic.
const BOOKING_WINDOW_DAYS = 14;

function bookingErrorMessage(error) {
  const message = String(error?.message || "");
  if (message.includes("slot_unavailable")) return "الموعد ده اتحجز للتو. اختار موعد تاني من القائمة.";
  if (message.includes("sign_in_required")) return "سجّل الدخول أولًا ثم أعد المحاولة.";
  if (message.includes("contact_required")) return "اكتب الاسم ورقم هاتف صحيحًا.";
  return "لم يتم الحجز. حدّث المواعيد وحاول تاني.";
}

async function loadDoctors() {
  const list = $("doctorResults");
  if (!list) return;
  list.innerHTML = '<p class="muted">جارٍ تحميل الأطباء...</p>';
  const { data, error } = await supabase
    .from("doctors")
    .select("id,full_name,professional_title,bio,governorate,city,consultation_fee,currency,clinic_id,doctor_specialties(specialties(name_ar))")
    .eq("is_active", true)
    .eq("license_verified", true)
    .order("full_name");
  if (error) {
    list.textContent = "تعذر تحميل الدليل حاليًا. حاول مرة أخرى لاحقًا.";
    status("تعذر الاتصال بدليل الأطباء: " + error.message, true);
    return;
  }
  const q = ($("doctorSearch")?.value || "").trim().toLocaleLowerCase("ar");
  const filtered = (data || []).filter((doctor) => {
    const specialties = (doctor.doctor_specialties || [])
      .map((item) => item.specialties?.name_ar || "").join(" ");
    const haystack = [doctor.full_name, doctor.professional_title, doctor.city, doctor.governorate, specialties]
      .filter(Boolean).join(" ").toLocaleLowerCase("ar");
    return !q || haystack.includes(q);
  });
  if (!filtered.length) {
    if (!q && !data?.length) {
      list.innerHTML = `
        <article class="doctor-card" aria-labelledby="directory-demo-title">
          <div class="doctor-card-head"><div class="doctor-avatar" aria-hidden="true">✚</div><div>
            <h3 id="directory-demo-title">جرّب خطوات الحجز</h3>
            <p class="fee">نموذج تجريبي، مش بروفايل دكتور</p>
          </div></div>
          <p>لسه مفيش مواعيد حقيقية معروضة في الدليل. في النموذج تقدر تختار موعد وتجرّب التأكيد من غير تسجيل دخول أو إرسال طلب.</p>
          <div class="slot-area"><a class="primary" style="display:block;text-align:center;text-decoration:none" href="./demo/booking/">افتح نموذج الحجز</a></div>
        </article>`;
    } else {
      list.innerHTML = '<div class="empty-state"><strong>مفيش نتائج مطابقة للبحث.</strong></div>';
    }
    return;
  }
  list.innerHTML = "";
  filtered.forEach((doctor) => {
    const card = document.createElement("article");
    card.className = "doctor-card";
    const specialties = (doctor.doctor_specialties || [])
      .map((item) => item.specialties?.name_ar).filter(Boolean).join("، ");
    const fee = doctor.consultation_fee == null ? "يُحدد لدى العيادة" :
      new Intl.NumberFormat("ar-EG").format(doctor.consultation_fee) + " " + (doctor.currency || "EGP");
    card.innerHTML = `
      <div class="doctor-card-head"><div class="doctor-avatar">✚</div><div>
        <h3>${escapeHtml(doctor.full_name)}</h3>
        <p>${escapeHtml(doctor.professional_title || "طبيب")}</p>
      </div></div>
      <p>${escapeHtml([doctor.city, doctor.governorate].filter(Boolean).join(" — ") || "الموقع غير محدد")}</p>
      <p>${escapeHtml(specialties || "التخصص غير مضاف")}</p>
      <p class="fee">الكشف: ${escapeHtml(fee)}</p>
      <button class="primary slot-button" type="button">عرض المواعيد المتاحة</button>
      <div class="slot-area" hidden></div>`;
    card.querySelector(".slot-button").addEventListener("click", () => loadSlots(doctor, card));
    list.appendChild(card);
  });
}

async function loadSlots(doctor, card) {
  const area = card.querySelector(".slot-area");
  area.hidden = false;
  area.innerHTML = '<p>جارٍ تحميل المواعيد...</p>';
  const { data, error } = await supabase.from("availability_slots")
    .select("id,starts_at,ends_at")
    .eq("doctor_id", doctor.id)
    .eq("is_available", true)
    .gt("starts_at", new Date().toISOString())
    .lte("starts_at", new Date(Date.now() + BOOKING_WINDOW_DAYS * 86400000).toISOString())
    .order("starts_at").limit(20);
  if (error) {
    area.textContent = "تعذر تحميل المواعيد.";
    return;
  }
  if (!data?.length) {
    area.textContent = "لا توجد مواعيد متاحة حاليًا لهذا الطبيب.";
    return;
  }
  // A signed-out visitor can see the times, but the booking form is not shown
  // to them: it used to render anyway and answered "sign in first" after they
  // had typed a name and phone, throwing their entry away.
  if (!currentUser) {
    area.innerHTML = `
      <div class="auth-gate">
        <p>المواعيد المتاحة (${data.length}) — عشان تبعت طلب حجز، سجّل دخولك الأول.</p>
        <ul class="slot-preview">${data.map((slot) =>
          `<li>${escapeHtml(formatDate(slot.starts_at))}</li>`).join("")}</ul>
        <div class="auth-gate-actions"><button type="button" class="primary slot-auth">تسجيل الدخول</button></div>
      </div>`;
    area.querySelector(".slot-auth")?.addEventListener("click", () => scrollToAuth("login"));
    return;
  }
  area.innerHTML = `
    <label>اختر الموعد</label>
    <select class="slot-select">${data.map((slot) =>
      `<option value="${escapeHtml(slot.id)}">${escapeHtml(formatDate(slot.starts_at))}</option>`
    ).join("")}</select>
    <label>اسم المريض</label><input class="patient-name" maxlength="120" autocomplete="name" placeholder="الاسم بالكامل">
    <label>رقم الهاتف</label><input class="patient-phone" maxlength="25" inputmode="tel" autocomplete="tel" placeholder="رقم للتواصل">
    <label>ملاحظة اختيارية</label><textarea class="patient-note" maxlength="500" rows="2" placeholder="معلومة تساعد العيادة على تنظيم الموعد (بدون تفاصيل طبية حساسة)"></textarea>
    <button class="primary send-booking" type="button">تأكيد الحجز</button>
    <p class="booking-feedback" aria-live="polite"></p>`;
  area.querySelector(".send-booking").addEventListener("click", async () => {
    const feedback = area.querySelector(".booking-feedback");
    if (!currentUser) {
      feedback.textContent = "سجّل الدخول أولًا ثم احجز تاني.";
      $("authPanel")?.scrollIntoView({ behavior: "smooth" });
      return;
    }
    const patientName = area.querySelector(".patient-name").value.trim();
    const patientPhone = area.querySelector(".patient-phone").value.trim();
    const note = area.querySelector(".patient-note").value.trim();
    if (patientName.length < 2 || patientPhone.length < 7) {
      feedback.textContent = "اكتب الاسم ورقم هاتف صحيحًا لإتمام الحجز.";
      return;
    }
    const { error: profileError } = await supabase.from("patient_profiles").upsert({
      user_id: currentUser.id, full_name: patientName, phone: patientPhone
    }, { onConflict: "user_id" });
    if (profileError) {
      feedback.textContent = "تعذر حفظ بيانات التواصل. حاول تسجيل الدخول مجددًا.";
      return;
    }
    const { error: bookingError } = await supabase.rpc("tabibi_book_slot", {
      p_slot: area.querySelector(".slot-select").value,
      p_name: patientName,
      p_phone: patientPhone,
      p_note: note || null
    });
    if (bookingError) {
      feedback.textContent = bookingErrorMessage(bookingError);
      return;
    }
    feedback.textContent = "تم تأكيد حجزك. الموعد بقى باسمك، والعيادة هتشوف بياناتك.";
    area.querySelector(".send-booking").disabled = true;
    await loadUserPortals(currentUser);
  });
}

$("doctorSearchBtn")?.addEventListener("click", loadDoctors);
$("doctorSearch")?.addEventListener("keydown", (event) => {
  if (event.key === "Enter") loadDoctors();
});

/* ------------------------------------------------------------------ *
 * Pharmacy directory
 * ------------------------------------------------------------------ */

async function loadPharmacies() {
  const list = $("pharmacyResults");
  if (!list) return;
  const { data, error } = await supabase.from("pharmacies")
    .select("id,name,phone,address,governorate,city,area")
    .eq("is_active", true).eq("is_verified", true).order("name");
  if (error) { list.textContent = "تعذر تحميل الصيدليات حاليًا."; return; }
  const areaFilter = ($("pharmacyArea")?.value || "").trim().toLocaleLowerCase("ar");
  const medicineName = ($("medicineSearch")?.value || "").trim();
  const filtered = (data || []).filter(p => !areaFilter ||
    [p.governorate, p.city, p.area, p.address].filter(Boolean).join(" ").toLocaleLowerCase("ar").includes(areaFilter));
  if (!filtered.length) {
    list.innerHTML = '<div class="empty-state">لا توجد صيدليات مشاركة موثقة في هذه المنطقة حتى الآن.</div>';
    return;
  }
  list.innerHTML = filtered.map(p => {
    const phone = String(p.phone || "").replace(/[^0-9+]/g, "");
    return `
      <article class="doctor-card">
        <h3>${escapeHtml(p.name)}</h3>
        <p>${escapeHtml([p.area, p.city, p.governorate].filter(Boolean).join("، "))}</p>
        <p>${escapeHtml(p.address || "العنوان غير متاح")}</p>
        <p>${medicineName ? "اسأل عن: " + escapeHtml(medicineName) + " — " : ""}اتصل للتأكد من التوافر والسعر مباشرة.</p>
        ${phone ? `<a class="primary call-pharmacy" href="tel:${escapeHtml(phone)}">اتصل بالصيدلية: ${escapeHtml(p.phone)}</a>` : '<p>رقم الهاتف غير متاح حاليًا.</p>'}
      </article>`;
  }).join("");
}
$("pharmacyArea")?.addEventListener("input", loadPharmacies);
$("pharmacySearchBtn")?.addEventListener("click", loadPharmacies);

/* ------------------------------------------------------------------ *
 * License document upload (private bucket, one folder per account)
 * ------------------------------------------------------------------ */

function describeFile(inputId, previewId) {
  const input = $(inputId), preview = $(previewId);
  if (!input || !preview) return;
  input.addEventListener("change", () => {
    const file = input.files?.[0];
    preview.hidden = !file;
    preview.textContent = file
      ? `الملف المختار: ${file.name} — ${(file.size / 1024 / 1024).toFixed(2)} ميجا`
      : "";
  });
}

function checkLicenseFile(file) {
  if (!file) return "ارفع صورة واضحة للترخيص.";
  if (file.size > MAX_LICENSE_BYTES) return "الملف أكبر من 5 ميجا. صوّر الترخيص بجودة أقل أو ابعته PDF أصغر.";
  if (!ALLOWED_LICENSE_TYPES.includes(file.type)) return "نوع الملف غير مدعوم. استخدم JPG أو PNG أو PDF.";
  return null;
}

async function uploadLicenseFile(user, file) {
  const safeName = (file.name || "license").replace(/[^\w.\-]+/g, "_").slice(-60);
  const path = `${user.id}/${Date.now()}-${safeName}`;
  const { error } = await supabase.storage
    .from(LICENSES_BUCKET)
    .upload(path, file, { cacheControl: "3600", upsert: false, contentType: file.type });
  if (error) return { path: null, error: error.message };
  return { path, error: null };
}

async function openLicenseDocument(path, button) {
  if (!path) return;
  const label = button.textContent;
  button.disabled = true;
  button.textContent = "جارٍ فتح الملف...";
  const { data, error } = await supabase.storage.from(LICENSES_BUCKET).createSignedUrl(path, 300);
  button.disabled = false;
  button.textContent = label;
  if (error || !data?.signedUrl) {
    button.insertAdjacentHTML("afterend", '<span class="doc-missing"> تعذر فتح الملف. تأكد إن مساحة التخزين اتعملت (شوف خطوات التركيب).</span>');
    return;
  }
  window.open(data.signedUrl, "_blank", "noopener");
}

/* ------------------------------------------------------------------ *
 * Provider application form
 * ------------------------------------------------------------------ */

function syncProviderTypeFields() {
  const type = $("providerType")?.value || "doctor";
  const isDoctor = type === "doctor";
  if ($("providerProfessionalTitleWrap")) $("providerProfessionalTitleWrap").hidden = !isDoctor;
  if ($("providerSpecialtyWrap")) $("providerSpecialtyWrap").hidden = !isDoctor;
  if ($("providerSpecialty")) $("providerSpecialty").required = isDoctor;
  const label = $("providerLicenseLabel"), hint = $("providerLicenseHint");
  if (label) {
    label.textContent = isDoctor ? "رقم ترخيص مزاولة المهنة"
      : (type === "hospital" ? "رقم ترخيص المستشفى" : "رقم ترخيص المنشأة");
  }
  if (hint) {
    hint.textContent = isDoctor
      ? "رقم القيد في نقابة الأطباء أو رقم ترخيص وزارة الصحة، كما هو مكتوب في الترخيص."
      : "رقم ترخيص وزارة الصحة للمنشأة، كما هو مكتوب في الترخيص.";
  }
}
$("providerType")?.addEventListener("change", syncProviderTypeFields);

async function loadProviderSpecialties() {
  const select = $("providerSpecialty");
  if (!select) return;
  const { data, error } = await supabase.from("specialties").select("id,name_ar").eq("is_active", true).order("name_ar");
  if (error) { if ($("providerApplyFeedback")) $("providerApplyFeedback").textContent = "تعذر تحميل التخصصات. يمكنك إعادة المحاولة لاحقًا."; return; }
  select.innerHTML = '<option value="">اختر التخصص</option>' + (data || []).map(s =>
    '<option value="' + escapeHtml(s.id) + '">' + escapeHtml(s.name_ar) + '</option>'
  ).join("");
}

async function myProviderApplication() {
  if (!currentUser) return null;
  const { data, error } = await supabase.from("provider_applications")
    .select("id,status,admin_note,created_at")
    .eq("user_id", currentUser.id)
    .order("created_at", { ascending: false })
    .limit(1);
  if (error) return null;
  return data?.[0] || null;
}

$("providerApplicationForm")?.addEventListener("submit", async (event) => {
  event.preventDefault();
  const feedback = $("providerApplyFeedback");
  const form = event.currentTarget;
  if (!currentUser) {
    feedback.textContent = "سجّل دخولك الأول من أعلى الصفحة.";
    $("providerAuthGate")?.scrollIntoView({ behavior: "smooth", block: "center" });
    return;
  }
  const type = form.elements.providerType.value;
  const licenseNumber = normalizeLicenseNumber(form.elements.licenseNumber.value);
  if (licenseNumber.length < 4) {
    feedback.textContent = "اكتب رقم الترخيص كامل (4 حروف أو أرقام على الأقل) كما هو مكتوب في الترخيص.";
    form.elements.licenseNumber.focus();
    return;
  }
  const file = $("providerLicenseFile")?.files?.[0] || null;
  const fileProblem = checkLicenseFile(file);
  if (fileProblem) {
    feedback.textContent = fileProblem;
    $("providerLicenseFile")?.focus();
    return;
  }
  const button = form.querySelector("button[type=submit]");
  button.disabled = true;
  feedback.textContent = "جارٍ رفع صورة الترخيص...";
  const upload = await uploadLicenseFile(currentUser, file);
  if (upload.error) {
    button.disabled = false;
    feedback.textContent = "تعذر رفع صورة الترخيص (" + upload.error.slice(0, 80) + "). الطلب ما اتبعتش. جرّب تاني، ولو الفشل اتكرر صغّر الصورة أو حوّلها PDF.";
    return;
  }

  const payload = {
    user_id: currentUser.id,
    provider_type: type,
    display_name: form.elements.displayName.value.trim(),
    professional_title: type === "doctor" ? (form.elements.professionalTitle.value.trim() || null) : null,
    specialty_id: type === "doctor" ? (form.elements.specialtyId.value || null) : null,
    phone: form.elements.phone.value.trim(),
    governorate: form.elements.governorate.value.trim(),
    city: form.elements.city.value.trim() || null,
    area: form.elements.area.value.trim() || null,
    address: form.elements.address.value.trim(),
    bio: form.elements.bio.value.trim() || null,
    license_number: licenseNumber,
    license_document_path: upload.path,
    license_document_note: null
  };

  const existing = await myProviderApplication();
  if (existing && ["pending", "approved"].includes(existing.status)) {
    button.disabled = false;
    feedback.innerHTML = `عندك طلب بالفعل وحالته: <strong>${escapeHtml(APPLICATION_STATUS_LABELS[existing.status] || existing.status)}</strong>. تابع حالته من <a href="./status.html">صفحة حالة الطلب</a>.`;
    return;
  }

  let saveError = null;
  if (existing && ["rejected", "needs_info"].includes(existing.status)) {
    feedback.textContent = "جارٍ إعادة إرسال الطلب بعد التعديل...";
    const { error } = await supabase.from("provider_applications").update({
      ...payload, status: "pending", admin_note: null, updated_at: new Date().toISOString()
    }).eq("id", existing.id);
    saveError = error;
  } else {
    feedback.textContent = "جارٍ إرسال الطلب...";
    const { error } = await supabase.from("provider_applications").insert(payload);
    saveError = error;
  }
  button.disabled = false;

  if (saveError) {
    feedback.textContent = saveError.code === "23505"
      ? "لديك طلب تسجيل سابق بالفعل. تابع حالته من صفحة حالة الطلب."
      : dbErrorHint(saveError, "تعذر إرسال الطلب. راجع البيانات وحاول مرة أخرى.");
    return;
  }

  form.reset();
  if ($("providerFilePreview")) $("providerFilePreview").hidden = true;
  syncProviderTypeFields();
  feedback.innerHTML = '<strong style="display:block;font-size:1.25rem;line-height:1.5;color:#0b3d2e;margin-bottom:.5rem">كمل طلبك في سطر واحد على <a href="mailto:tabibibooking@gmail.com" dir="ltr" style="overflow-wrap:anywhere">tabibibooking@gmail.com</a> واكتب اسم العيادة والتخصص.</strong>ابعت الاسم والتخصص بس، من غير رقم أو صورة الترخيص. دي الخطوة اللي بتوصل طلبك لفريق طبيبي عشان نتابعه.<br>تم استلام طلبك مع صورة الترخيص، وهيفضل مخفي عن الجمهور لحد المراجعة والاعتماد. حالة الطلب موجودة في <a href="./status.html">صفحة حالة الطلب</a>.';
  feedback.tabIndex = -1;
  feedback.focus({ preventScroll: true });
  feedback.scrollIntoView({ block: "start", behavior: "instant" });
});

/* ------------------------------------------------------------------ *
 * Pharmacy registration form
 * ------------------------------------------------------------------ */

$("pharmacyJoinForm")?.addEventListener("submit", async (e) => {
  e.preventDefault();
  const form = e.currentTarget;
  const feedback = $("pharmacyJoinFeedback");
  if (!currentUser) {
    feedback.textContent = "أنشئ حسابًا أو سجّل الدخول أولًا لتسجيل الصيدلية.";
    $("pharmacyAuthGate")?.scrollIntoView({ behavior: "smooth", block: "center" });
    return;
  }
  const licenseNumber = normalizeLicenseNumber(form.elements.licenseNumber.value);
  if (licenseNumber.length < 4) {
    feedback.textContent = "اكتب رقم ترخيص الصيدلية كامل (4 حروف أو أرقام على الأقل).";
    form.elements.licenseNumber.focus();
    return;
  }
  if (!$("pharmacyPermitConfirmed")?.checked) {
    feedback.textContent = "لازم تأكد إن الصيدلية مرخصة ورقم الترخيص صحيح.";
    return;
  }
  const file = $("pharmacyPermitFile")?.files?.[0] || null;
  const fileProblem = checkLicenseFile(file);
  if (fileProblem) {
    feedback.textContent = fileProblem;
    $("pharmacyPermitFile")?.focus();
    return;
  }

  const { data: existing, error: existingError } = await supabase.from("pharmacies")
    .select("id,is_verified").eq("owner_user_id", currentUser.id).limit(1);
  if (existingError) {
    feedback.textContent = dbErrorHint(existingError, "تعذر التحقق من تسجيل سابق. حاول مرة أخرى.");
    return;
  }
  if (existing?.length) {
    feedback.innerHTML = 'عندك تسجيل صيدلية بالفعل على نفس الحساب. تابع حالته من <a href="./status.html">صفحة حالة الطلب</a>.';
    return;
  }

  const button = form.querySelector("button[type=submit]");
  button.disabled = true;
  feedback.textContent = "جارٍ رفع صورة الرخصة...";
  const upload = await uploadLicenseFile(currentUser, file);
  if (upload.error) {
    button.disabled = false;
    feedback.textContent = "تعذر رفع صورة الرخصة (" + upload.error.slice(0, 80) + "). التسجيل ما اتبعتش. جرّب تاني، ولو الفشل اتكرر صغّر الصورة أو حوّلها PDF.";
    return;
  }
  const documentPath = upload.path;
  feedback.textContent = "جارٍ إرسال التسجيل...";
  const { error } = await supabase.from("pharmacies").insert({
    owner_user_id: currentUser.id,
    name: form.elements.name.value.trim(),
    phone: form.elements.phone.value.trim(),
    address: form.elements.address.value.trim(),
    governorate: form.elements.governorate.value.trim(),
    city: form.elements.city.value.trim() || null,
    area: form.elements.area.value.trim(),
    license_number: licenseNumber,
    license_document_path: documentPath,
    permit_confirmed: true
  });
  button.disabled = false;
  if (error) {
    feedback.textContent = error.code === "23505"
      ? "الحساب مسجل بالفعل بصيدلية. تابع الحالة من صفحة حالة الطلب."
      : dbErrorHint(error, "تعذر إرسال التسجيل. راجع البيانات وحاول مرة أخرى.");
    return;
  }
  form.reset();
  if ($("pharmacyFilePreview")) $("pharmacyFilePreview").hidden = true;
  feedback.innerHTML = 'وصل طلب تسجيل الصيدلية للمراجعة مع صورة الرخصة. لن تظهر للجمهور قبل التحقق والتفعيل. تابع الحالة من <a href="./status.html">صفحة حالة الطلب</a>.';
});

/* ------------------------------------------------------------------ *
 * Admin review: provider applications and pharmacy registrations
 * ------------------------------------------------------------------ */

async function isAdmin(user) {
  const { data } = await supabase.from("platform_admins").select("user_id").eq("user_id", user.id).maybeSingle();
  return !!data;
}

async function refreshAdminBadge() {
  const badge = $("adminBadge");
  if (!badge) return;
  const [providers, pharmacies] = await Promise.all([
    supabase.from("provider_applications").select("id", { count: "exact", head: true }).in("status", ["pending", "needs_info"]),
    supabase.from("pharmacies").select("id", { count: "exact", head: true }).eq("is_verified", false).eq("is_active", false).is("review_note", null)
  ]);
  const total = (providers.count || 0) + (pharmacies.count || 0);
  badge.hidden = false;
  badge.textContent = total
    ? `في ${total} طلب مستني مراجعتك (${providers.count || 0} مقدم خدمة، ${pharmacies.count || 0} صيدلية). الصفحة بتتحدث لوحدها.`
    : "مفيش طلبات جديدة دلوقتي. الصفحة بتتحدث لوحدها.";
  badge.classList.toggle("is-new", total > 0);
}

async function loadAdminDashboard(user) {
  const panel = $("adminReview");
  if (!panel) return;
  if (!(await isAdmin(user))) {
    panel.hidden = true;
    if ($("pharmacyReview")) $("pharmacyReview").hidden = true;
    return;
  }
  panel.hidden = false;
  if ($("pharmacyReview")) $("pharmacyReview").hidden = false;
  await Promise.all([renderProviderApplications(), renderPharmacyApplications()]);
  await refreshAdminBadge();
  if (!adminBadgeTimer) adminBadgeTimer = setInterval(refreshAdminBadge, 60000);
}

async function renderProviderApplications() {
  const list = $("providerApplications");
  if (!list) return;
  list.textContent = "جارٍ تحميل طلبات مقدمي الخدمة...";
  const { data, error } = await supabase.from("provider_applications")
    .select("id,provider_type,display_name,professional_title,phone,governorate,city,area,address,bio,status,created_at,specialty_id,license_number,license_document_path,license_document_note,admin_note,specialties(name_ar)")
    .in("status", ["pending", "needs_info"]).order("created_at");
  if (error) {
    list.textContent = dbErrorHint(error, "تعذر تحميل الطلبات. راجع صلاحيات الإدارة.");
    return;
  }
  if (!data?.length) { list.textContent = "لا توجد طلبات جديدة للمراجعة."; return; }
  list.innerHTML = data.map(a => `
    <article class="doctor-card" data-id="${escapeHtml(a.id)}">
      <h3>${escapeHtml(a.display_name)} — ${escapeHtml(PROVIDER_TYPE_LABELS[a.provider_type] || "مقدم خدمة")}</h3>
      <p>${escapeHtml([a.professional_title, a.specialties?.name_ar].filter(Boolean).join(" • "))}</p>
      <p>${escapeHtml([a.phone, a.governorate, a.city, a.area, a.address].filter(Boolean).join(" — "))}</p>
      <p>${escapeHtml(a.bio || "")}</p>
      <div class="license-line"><strong>رقم الترخيص:</strong> ${a.license_number ? escapeHtml(a.license_number) : '<span class="doc-missing">غير مذكور — مينفعش تعتمد الطلب</span>'}</div>
      <div class="doc-row">
        ${a.license_document_path
          ? '<button class="open-doc" type="button">افتح صورة الترخيص</button>'
          : '<span class="doc-missing">بدون صورة ترخيص</span>'}
      </div>
      <p class="muted">تاريخ التسجيل: ${escapeHtml(formatDate(a.created_at))}</p>
      <label class="check"><input type="checkbox" class="license-check"> <span>راجعت صورة الترخيص وتأكدت إن الرقم مكتوب فيها ومطابق للي مكتوب فوق.</span></label>
      <div class="doc-row">
        <button class="primary approve-provider" type="button">اعتماد ونشر بعد التحقق</button>
        <button class="auth-secondary reject-provider" type="button">رفض الطلب</button>
      </div>
      <div class="reject-box" hidden>
        <textarea class="reject-reason" maxlength="400" placeholder="اكتب سبب الرفض أو المطلوب توضيحه (مقدم الخدمة هيشوفه في صفحة حالة الطلب)"></textarea>
        <div class="doc-row"><button class="primary confirm-reject" type="button">تأكيد الرفض</button></div>
      </div>
      <p class="booking-feedback" aria-live="polite"></p>
    </article>`).join("");

  list.querySelectorAll("article").forEach(card => {
    const id = card.dataset.id;
    const feedback = card.querySelector(".booking-feedback");
    const application = data.find(x => x.id === id);
    card.querySelector(".open-doc")?.addEventListener("click", (e) => openLicenseDocument(application.license_document_path, e.currentTarget));
    card.querySelector(".approve-provider").addEventListener("click", (e) => {
      if (!card.querySelector(".license-check")?.checked) {
        feedback.textContent = "علّم أول إنك راجعت صورة الترخيص. الاعتماد من غير مراجعة ترخيص في دليل طبي مش مقبول.";
        return;
      }
      reviewProvider(id, "approve", null, card, e.currentTarget);
    });
    card.querySelector(".reject-provider").addEventListener("click", () => {
      const box = card.querySelector(".reject-box");
      box.hidden = !box.hidden;
      if (!box.hidden) box.querySelector(".reject-reason").focus();
    });
    card.querySelector(".confirm-reject").addEventListener("click", (e) => {
      const reason = card.querySelector(".reject-reason").value.trim();
      if (!reason) { feedback.textContent = "اكتب سبب الرفض الأول عشان مقدم الخدمة يعرف يعمل إيه."; return; }
      reviewProvider(id, "reject", reason, card, e.currentTarget);
    });
  });
}

function reviewErrorMessage(error) {
  const message = String(error?.message || "");
  if (message.includes("license_number_required")) return "الطلب مفيهوش رقم ترخيص. اطلب من مقدم الخدمة يبعته قبل الاعتماد.";
  if (message.includes("license_document_required")) return "الطلب مفيهوش صورة ترخيص. اطلب من مقدم الخدمة يرفعها قبل الاعتماد.";
  if (message.includes("license_document_missing")) return "صورة الترخيص مسجلة في الطلب بس مش موجودة في التخزين. اطلب رفعها تاني قبل الاعتماد.";
  if (message.includes("not_authorized")) return "الحساب ده مش أدمن على المنصة. سجّل دخول بحساب الإدارة.";
  if (message.includes("does not exist") && message.includes("function")) return "قاعدة البيانات لسه محتاجة ملف SQL الجديد. شغّله من Supabase → SQL Editor.";
  return dbErrorHint(error, "تعذر تحديث الطلب. جرّب تاني.");
}

async function reviewProvider(id, decision, note, card, button) {
  const feedback = card.querySelector(".booking-feedback");
  button.disabled = true;
  feedback.textContent = decision === "approve" ? "جارٍ الاعتماد والنشر..." : "جارٍ تحديث الطلب...";
  const { error } = await supabase.rpc("review_provider_application", {
    p_application_id: id,
    p_decision: decision,
    p_note: note
  });
  button.disabled = false;
  if (error) { feedback.textContent = reviewErrorMessage(error); return; }
  await loadAdminDashboard(currentUser);
  if (decision === "approve") await loadDoctors();
}

async function renderPharmacyApplications() {
  const list = $("pharmacyApplications");
  if (!list) return;
  list.textContent = "جارٍ تحميل طلبات الصيدليات...";
  const { data, error } = await supabase.from("pharmacies")
    .select("id,name,phone,address,governorate,city,area,license_number,license_document_path,created_at")
    .eq("is_verified", false).eq("is_active", false).is("review_note", null).order("created_at");
  if (error) {
    list.textContent = dbErrorHint(error, "تعذر تحميل طلبات الصيدليات.");
    return;
  }
  if (!data?.length) { list.textContent = "لا توجد طلبات صيدليات جديدة."; return; }
  list.innerHTML = data.map(p => `
    <article class="doctor-card" data-id="${escapeHtml(p.id)}">
      <h3>${escapeHtml(p.name)}</h3>
      <p>${escapeHtml([p.area, p.city, p.governorate].filter(Boolean).join("، "))}</p>
      <p>${escapeHtml(p.address || "")}</p>
      <p>هاتف: <a href="tel:${escapeHtml(String(p.phone || "").replace(/[^0-9+]/g, ""))}">${escapeHtml(p.phone || "")}</a></p>
      <div class="license-line"><strong>رقم الترخيص:</strong> ${p.license_number ? escapeHtml(p.license_number) : '<span class="doc-missing">غير مذكور</span>'}</div>
      <div class="doc-row">${p.license_document_path ? '<button class="open-doc" type="button">افتح صورة الرخصة</button>' : '<span class="doc-missing">بدون صورة رخصة</span>'}</div>
      <p class="muted">تاريخ التسجيل: ${escapeHtml(formatDate(p.created_at))}</p>
      <label class="check"><input type="checkbox" class="license-check"> <span>راجعت رخصة الصيدلية وتأكدت من الرقم قبل التفعيل.</span></label>
      <div class="doc-row">
        <button class="primary approve-pharmacy" type="button">فعّل الصيدلية</button>
        <button class="auth-secondary reject-pharmacy" type="button">رفض</button>
      </div>
      <div class="reject-box" hidden>
        <textarea class="reject-reason" maxlength="400" placeholder="سبب الرفض (صاحب الصيدلية هيشوفه في صفحة حالة الطلب)"></textarea>
        <div class="doc-row"><button class="primary confirm-reject" type="button">تأكيد الرفض</button></div>
      </div>
      <p class="booking-feedback" aria-live="polite"></p>
    </article>`).join("");

  list.querySelectorAll("article").forEach(card => {
    const pharmacy = data.find(x => x.id === card.dataset.id);
    const feedback = card.querySelector(".booking-feedback");
    card.querySelector(".open-doc")?.addEventListener("click", (e) => openLicenseDocument(pharmacy.license_document_path, e.currentTarget));
    card.querySelector(".approve-pharmacy").addEventListener("click", async (e) => {
      const button = e.currentTarget;
      if (!card.querySelector(".license-check")?.checked) {
        feedback.textContent = "علّم الأول إنك راجعت رخصة الصيدلية.";
        return;
      }
      button.disabled = true;
      const { error } = await supabase.rpc("review_pharmacy", {
        p_pharmacy_id: pharmacy.id, p_decision: "approve", p_note: null
      });
      button.disabled = false;
      if (error) { feedback.textContent = reviewErrorMessage(error); return; }
      feedback.textContent = "تم تفعيل الصيدلية وظهرت في الدليل.";
      await loadAdminDashboard(currentUser);
      await loadPharmacies();
    });
    card.querySelector(".reject-pharmacy").addEventListener("click", () => {
      const box = card.querySelector(".reject-box");
      box.hidden = !box.hidden;
      if (!box.hidden) box.querySelector(".reject-reason").focus();
    });
    card.querySelector(".confirm-reject").addEventListener("click", async (e) => {
      const button = e.currentTarget;
      const reason = card.querySelector(".reject-reason").value.trim();
      if (!reason) { feedback.textContent = "اكتب سبب الرفض الأول."; return; }
      button.disabled = true;
      const { error } = await supabase.rpc("review_pharmacy", {
        p_pharmacy_id: pharmacy.id, p_decision: "reject", p_note: reason
      });
      button.disabled = false;
      if (error) { feedback.textContent = reviewErrorMessage(error); return; }
      feedback.textContent = "تم رفض الطلب. الصيدلية مش هتظهر للجمهور.";
      await loadAdminDashboard(currentUser);
    });
  });
}

/* ------------------------------------------------------------------ *
 * Patient bookings and doctor portal
 * ------------------------------------------------------------------ */

// The platform's own email to the doctor. The function looks the booking up
// itself, so nothing here can change who is told or what it says.
async function notifyDoctor(bookingId, kind) {
  if (!bookingId) return;
  try {
    const { error } = await supabase.functions.invoke("notify", { body: { booking_id: bookingId, kind } });
    if (error) console.warn("notification failed", error.message || error);
  } catch (error) {
    console.warn("notification failed", error);
  }
}

async function updateBooking(id, newStatus, button) {
  button.disabled = true;
  const { error } = await supabase.rpc("update_booking_status", {
    p_booking_id: id, p_new_status: newStatus
  });
  if (error) {
    const feedback = button.closest("article")?.querySelector(".booking-feedback");
    if (feedback) feedback.textContent = "تعذر تحديث الطلب. قد تكون حالته تغيرت بالفعل.";
    button.disabled = false;
    return;
  }
  if (newStatus === "cancelled") await notifyDoctor(id, "cancelled");
  await loadUserPortals(currentUser);
}

async function loadUserPortals(user) {
  const patientPanel = $("patientBookings");
  const patientList = $("patientBookingList");
  if (patientPanel && patientList) {
    patientPanel.hidden = false;
    patientList.textContent = "جارٍ تحميل طلباتك...";
    const { data: patientRows, error: patientError } = await supabase.from("booking_requests")
      .select("id,patient_name,patient_phone,status,note,created_at,doctors(full_name,professional_title),availability_slots(starts_at,ends_at)")
      .eq("patient_user_id", user.id).order("created_at", { ascending: false }).limit(30);
    if (patientError) patientList.textContent = "تعذر تحميل سجل الحجوزات.";
    else if (!patientRows?.length) patientList.textContent = "لا توجد طلبات حجز مرتبطة بحسابك حتى الآن.";
    else {
      patientList.innerHTML = patientRows.map(b => `
        <article class="doctor-card">
          <h3>${escapeHtml(b.doctors?.full_name || "طبيب")}</h3>
          <p>${escapeHtml(b.doctors?.professional_title || "")}</p>
          <p>الموعد: ${escapeHtml(b.availability_slots?.starts_at ? formatDate(b.availability_slots.starts_at) : "غير متاح")}</p>
          <p>حالة الطلب: <strong>${escapeHtml(({ pending: "قيد المراجعة", confirmed: "مؤكد", cancelled: "ملغي", completed: "مكتمل" })[b.status] || b.status)}</strong></p>
          ${["pending", "confirmed"].includes(b.status) ? '<button class="auth-secondary cancel-patient" data-id="' + escapeHtml(b.id) + '" type="button">إلغاء الحجز</button>' : ""}
          <p class="booking-feedback" aria-live="polite"></p>
        </article>`).join("");
      patientList.querySelectorAll(".cancel-patient").forEach(button =>
        button.addEventListener("click", () => updateBooking(button.dataset.id, "cancelled", button)));
    }
  }

  const { data: doctor, error: doctorError } = await supabase.from("doctors")
    .select("id,full_name,professional_title,governorate,city,governorate_id,area_id,phone_public,bio,consultation_fee,currency,is_active,license_verified")
    .eq("user_id", user.id).maybeSingle();
  const doctorPanel = $("doctorPortal");
  if (!doctorPanel) return;
  if (doctorError || !doctor) { doctorPanel.hidden = true; return; }
  doctorPanel.hidden = false;
  if (!doctor.is_active || !doctor.license_verified) {
    $("doctorBookingList").textContent = "ملف الطبيب قيد مراجعة الإدارة والتحقق من الترخيص. ستظهر أدوات إدارة المواعيد بعد الاعتماد.";
    $("slotCreateForm").hidden = true;
    if ($("doctorProfileForm")) $("doctorProfileForm").hidden = true;
    if ($("doctorSlotList")) $("doctorSlotList").textContent = "";
    return;
  }
  $("slotCreateForm").hidden = false;
  if ($("doctorProfileForm")) $("doctorProfileForm").hidden = false;
  fillDoctorProfile(doctor);
  await renderDoctorToday(doctor);
  await renderDoctorMonth(doctor);
  await renderDoctorSlots(doctor);
  await renderDoctorNotifications(doctor);
  const { data: doctorRows, error: doctorBookingsError } = await supabase.from("booking_requests")
    .select("id,patient_name,patient_phone,note,status,created_at,availability_slots(starts_at,ends_at)")
    .eq("doctor_id", doctor.id).order("created_at", { ascending: false }).limit(50);
  const list = $("doctorBookingList");
  if (doctorBookingsError) { list.textContent = "تعذر تحميل طلبات المرضى."; return; }
  if (!doctorRows?.length) { list.textContent = "لا توجد طلبات حجز حتى الآن."; return; }
  list.innerHTML = doctorRows.map(b => `
    <article class="doctor-card">
      <h3>${escapeHtml(b.patient_name)}</h3>
      <p>الهاتف: <a href="tel:${escapeHtml(String(b.patient_phone).replace(/[^0-9+]/g, ""))}">${escapeHtml(b.patient_phone)}</a></p>
      <p>الموعد: ${escapeHtml(b.availability_slots?.starts_at ? formatDate(b.availability_slots.starts_at) : "غير متاح")}</p>
      <p>ملاحظة: ${escapeHtml(b.note || "—")}</p>
      <p>الحالة: <strong>${escapeHtml(({ pending: "قيد المراجعة", confirmed: "مؤكد", cancelled: "ملغي", completed: "مكتمل" })[b.status] || b.status)}</strong></p>
      ${b.status === "pending" ? '<button class="auth-secondary doctor-cancel" data-id="' + escapeHtml(b.id) + '" type="button">إلغاء الطلب</button>' : ""}
      ${b.status === "confirmed" ? '<button class="auth-secondary doctor-complete" data-id="' + escapeHtml(b.id) + '" type="button">تسجيل كمكتمل</button><button class="auth-secondary doctor-cancel" data-id="' + escapeHtml(b.id) + '" type="button">إلغاء الموعد</button>' : ""}
      <p class="booking-feedback" aria-live="polite"></p>
    </article>`).join("");
  list.querySelectorAll(".doctor-cancel").forEach(button => button.addEventListener("click", () => updateBooking(button.dataset.id, "cancelled", button)));
  list.querySelectorAll(".doctor-complete").forEach(button => button.addEventListener("click", () => updateBooking(button.dataset.id, "completed", button)));
}

/* ------------------------------------------------------------------ *
 * Doctor portal: public profile, availability, and the slot list
 * ------------------------------------------------------------------ */

// Governorate, area and specialty are lists, not free text: the same area typed
// six ways is six pages and six different booking counts.
let placesCache = null;

async function loadPlaces() {
  if (placesCache) return placesCache;
  const [govs, areas, specs] = await Promise.all([
    supabase.from("governorates").select("id,name_ar").order("sort_order"),
    supabase.from("areas").select("id,governorate_id,name_ar").order("name_ar"),
    supabase.from("specialties").select("id,name_ar").order("name_ar"),
  ]);
  placesCache = {
    governorates: govs.data || [],
    areas: areas.data || [],
    specialties: specs.data || [],
  };
  return placesCache;
}

function fillAreaOptions(governorateId, selectedAreaId) {
  const areaSelect = $("docArea");
  if (!areaSelect) return;
  const areas = (placesCache?.areas || []).filter(area => String(area.governorate_id) === String(governorateId));
  areaSelect.innerHTML = '<option value="">اختار المنطقة</option>' +
    areas.map(area => `<option value="${area.id}">${escapeHtml(area.name_ar)}</option>`).join("");
  areaSelect.value = selectedAreaId ? String(selectedAreaId) : "";
}

async function fillDoctorProfile(doctor) {
  const form = $("doctorProfileForm");
  if (!form || !doctor) return;
  form.elements.fee.value = doctor.consultation_fee == null ? "" : String(doctor.consultation_fee);
  form.elements.title.value = doctor.professional_title || "";
  form.elements.phone.value = doctor.phone_public || "";
  form.elements.bio.value = doctor.bio || "";
  const places = await loadPlaces();
  const govSelect = $("docGovernorate");
  govSelect.innerHTML = '<option value="">اختار المحافظة</option>' +
    places.governorates.map(gov => `<option value="${gov.id}">${escapeHtml(gov.name_ar)}</option>`).join("");
  govSelect.value = doctor.governorate_id ? String(doctor.governorate_id) : "";
  fillAreaOptions(doctor.governorate_id, doctor.area_id);
  const specSelect = $("docSpecialty");
  specSelect.innerHTML = '<option value="">اختار التخصص</option>' +
    places.specialties.map(spec => `<option value="${spec.id}">${escapeHtml(spec.name_ar)}</option>`).join("");
  const { data: mine } = await supabase.from("doctor_specialties")
    .select("specialty_id").eq("doctor_id", doctor.id).limit(1);
  specSelect.value = mine?.[0]?.specialty_id ? String(mine[0].specialty_id) : "";
}

$("docGovernorate")?.addEventListener("change", event => fillAreaOptions(event.target.value, null));

$("doctorProfileForm")?.addEventListener("submit", async event => {
  event.preventDefault();
  const form = event.currentTarget;
  const button = form.querySelector("button[type=submit]");
  const feedback = $("doctorProfileFeedback");
  if (!currentUser) { feedback.textContent = "سجّل دخولك أولًا."; return; }
  const fee = Number(form.elements.fee.value);
  if (!Number.isFinite(fee) || fee < 0 || fee > 100000) {
    feedback.textContent = "اكتب سعر كشف صحيح بالجنيه.";
    return;
  }
  button.disabled = true;
  feedback.textContent = "جارٍ الحفظ...";
  const places = await loadPlaces();
  const govId = form.elements.governorate.value || null;
  const areaId = form.elements.area.value || null;
  const specId = form.elements.specialty.value || null;
  const govName = places.governorates.find(gov => String(gov.id) === govId)?.name_ar || null;
  const areaName = places.areas.find(area => String(area.id) === areaId)?.name_ar || null;
  if (!govId || !areaId || !specId) {
    feedback.textContent = "اختار التخصص والمحافظة والمنطقة.";
    button.disabled = false;
    return;
  }
  try {
    const { error } = await supabase.from("doctors").update({
      consultation_fee: fee,
      currency: "EGP",
      professional_title: form.elements.title.value.trim() || null,
      governorate_id: Number(govId),
      area_id: Number(areaId),
      // The text columns stay in step so the public card and the search keep
      // working; the ids are the source of truth for browsing and counting.
      governorate: govName,
      city: areaName,
      phone_public: form.elements.phone.value.trim() || null,
      bio: form.elements.bio.value.trim() || null,
      updated_at: new Date().toISOString()
    }).eq("user_id", currentUser.id);
    if (error) {
      feedback.textContent = "تعذر حفظ البيانات. جرّب تاني.";
      return;
    }
    const { data: mine } = await supabase.from("doctors").select("id").eq("user_id", currentUser.id).maybeSingle();
    if (mine?.id) {
      await supabase.from("doctor_specialties").delete().eq("doctor_id", mine.id);
      const { error: specError } = await supabase.from("doctor_specialties").insert({ doctor_id: mine.id, specialty_id: specId });
      if (specError) {
        feedback.textContent = "اتحفظت البيانات، لكن التخصص مش اتحفظ. جرّب تاني.";
        return;
      }
    }
    feedback.textContent = "تم حفظ بيانات ملفك، والسعر اللي كتبته هو اللي المرضى هيشوفوه.";
    await loadDoctors();
  } finally {
    button.disabled = false;
  }
});

function slotRangeError(form) {
  const from = form.elements.fromDate.value, to = form.elements.toDate.value;
  if (!from || !to) return "اختار تاريخ البداية وتاريخ النهاية.";
  const startDay = new Date(from + "T00:00:00"), endDay = new Date(to + "T00:00:00");
  if (Number.isNaN(startDay.getTime()) || Number.isNaN(endDay.getTime())) return "التواريخ غير صحيحة.";
  if (endDay < startDay) return "تاريخ النهاية لازم يكون بعد تاريخ البداية.";
  const spanDays = Math.round((endDay - startDay) / 86400000) + 1;
  if (spanDays > 62) return "أقصى مدة للمرة الواحدة شهرين. قسّمها على دفعتين.";
  const [fh, fm] = form.elements.fromTime.value.split(":").map(Number);
  const [th, tm] = form.elements.toTime.value.split(":").map(Number);
  if (!Number.isFinite(fh) || !Number.isFinite(th)) return "اختار وقت البداية والنهاية.";
  if (th * 60 + tm <= fh * 60 + fm) return "وقت النهاية لازم يكون بعد وقت البداية.";
  if (!form.querySelectorAll("input[name=weekday]:checked").length) return "اختار يوم واحد على الأقل من أيام الأسبوع.";
  return null;
}

function buildSlots(form, doctorId) {
  const startDay = new Date(form.elements.fromDate.value + "T00:00:00");
  const endDay = new Date(form.elements.toDate.value + "T00:00:00");
  const [fh, fm] = form.elements.fromTime.value.split(":").map(Number);
  const [th, tm] = form.elements.toTime.value.split(":").map(Number);
  const minutes = Number(form.elements.slotMinutes.value) || 20;
  const days = [...form.querySelectorAll("input[name=weekday]:checked")].map(input => Number(input.value));
  const now = Date.now();
  const rows = [];
  for (let day = new Date(startDay); day <= endDay; day.setDate(day.getDate() + 1)) {
    if (!days.includes(day.getDay())) continue;
    for (let minute = fh * 60 + fm; minute + minutes <= th * 60 + tm; minute += minutes) {
      const starts = new Date(day);
      starts.setHours(Math.floor(minute / 60), minute % 60, 0, 0);
      if (starts.getTime() <= now) continue;
      rows.push({
        doctor_id: doctorId,
        starts_at: starts.toISOString(),
        ends_at: new Date(starts.getTime() + minutes * 60000).toISOString(),
        is_available: true
      });
    }
  }
  return rows;
}

$("slotCreateForm")?.addEventListener("submit", async event => {
  event.preventDefault();
  const form = event.currentTarget;
  const button = form.querySelector("button[type=submit]");
  const feedback = $("slotCreateFeedback");
  if (!currentUser) { feedback.textContent = "سجّل دخولك أولًا."; return; }
  const problem = slotRangeError(form);
  if (problem) { feedback.textContent = problem; return; }
  button.disabled = true;
  feedback.textContent = "جارٍ إضافة المواعيد...";
  try {
    const { data: doctor } = await supabase.from("doctors")
      .select("id,is_active,license_verified").eq("user_id", currentUser.id).maybeSingle();
    if (!doctor || !doctor.is_active || !doctor.license_verified) {
      feedback.textContent = "لا يمكن إضافة مواعيد قبل اعتماد ملف الطبيب.";
      return;
    }
    const rows = buildSlots(form, doctor.id);
    if (!rows.length) { feedback.textContent = "مفيش مواعيد جديدة في المدى ده. راجع الأيام والأوقات."; return; }
    if (rows.length > 200) { feedback.textContent = "العدد كبير (أكثر من ٢٠٠ موعد). قلّل المدة أو الأيام."; return; }
    const { data: inserted, error } = await supabase.from("availability_slots")
      .upsert(rows, { onConflict: "doctor_id,starts_at", ignoreDuplicates: true })
      .select("id");
    if (error) { feedback.textContent = "تعذر إضافة المواعيد. جرّب تاني."; return; }
    const added = (inserted || []).length;
    const already = rows.length - added;

    // Re-declaring a range is a statement that the whole range is bookable, so
    // slots the doctor had hidden inside it come back. Slots with a booking are
    // left alone: those must be cancelled first, never silently re-shown.
    const starts = rows.map(row => row.starts_at).sort();
    const { data: existing } = await supabase.from("availability_slots")
      .select("id,is_available,starts_at")
      .eq("doctor_id", doctor.id)
      .in("starts_at", starts);
    const hiddenIds = (existing || []).filter(slot => !slot.is_available).map(slot => slot.id);
    let shown = 0;
    if (hiddenIds.length) {
      const { data: bookedRows } = await supabase.from("booking_requests")
        .select("slot_id").eq("doctor_id", doctor.id).eq("status", "confirmed").in("slot_id", hiddenIds);
      const bookedIds = new Set((bookedRows || []).map(row => row.slot_id));
      const toShow = hiddenIds.filter(id => !bookedIds.has(id));
      if (toShow.length) {
        const { error: showError } = await supabase.from("availability_slots")
          .update({ is_available: true }).in("id", toShow).eq("doctor_id", doctor.id);
        if (!showError) shown = toShow.length;
      }
    }

    if (added === 0 && shown === 0) {
      feedback.textContent = "المواعيد دي مضافة عندك بالفعل، مفيش جديد اتضاف.";
    } else {
      const parts = [];
      if (added) parts.push("أضفت " + added + " موعد");
      if (shown) parts.push(shown + " كانوا مخفيين ورجعوا ظاهرين");
      if (already) parts.push(already + " كانوا مضافة قبل كده");
      feedback.textContent = "تم: " + parts.join("، ") + ".";
    }
    await renderDoctorSlots(doctor);
  } catch (error) {
    feedback.textContent = "حصل خطأ غير متوقع. جرّب تاني.";
  } finally {
    button.disabled = false;
  }
});

// The doctor's reason to open the platform before a clinic day: what is waiting
// for him tomorrow, names and phones first, with no click needed.
// What the doctor is paying for, in one box: his month, and what his area and
// specialty did. Every figure is a count of booking rows whose time has passed.
async function renderDoctorMonth(doctor) {
  const box = $("doctorMonth");
  if (!box) return;
  const { data, error } = await supabase.rpc("tabibi_doctor_month_summary", { p_doctor_id: doctor.id });
  box.hidden = false;
  if (error || !data) {
    box.innerHTML = '<h3>ملخص الشهر</h3><p>تعذر تحميل ملخص الشهر.</p>';
    return;
  }
  const monthLabel = new Intl.DateTimeFormat("ar-EG", { month: "long", year: "numeric" })
    .format(new Date(data.month + "-01T00:00:00"));
  box.innerHTML = `
    <h3>ملخص ${escapeHtml(monthLabel)}</h3>
    <div class="today-row"><span>حجوزاتك اللي حصلت</span><strong>${data.own_confirmed}</strong></div>
    <div class="today-row"><span>حجوزات اتلغت</span><strong>${data.own_cancelled}</strong></div>
    ${data.area_name ? `<div class="today-row"><span>حجوزات ${escapeHtml(data.area_name)} الشهر ده</span><strong>${data.area_confirmed}</strong></div>` : ""}
    ${data.area_name && data.specialty_name ? `<div class="today-row"><span>${escapeHtml(data.specialty_name)} في ${escapeHtml(data.area_name)}</span><strong>${data.area_specialty_confirmed}</strong></div>` : ""}
    <p class="muted">الأرقام دي محسوبة من الحجوزات اللي وقتها عدّى فعلًا، والحجوزات الملغية محسوبة لوحدها.</p>`;
}

async function renderDoctorToday(doctor) {
  const box = $("doctorToday");
  if (!box) return;
  const cairoNow = new Date(new Date().toLocaleString("en-US", { timeZone: "Africa/Cairo" }));
  const offset = Date.now() - cairoNow.getTime();
  const start = new Date(cairoNow); start.setHours(0, 0, 0, 0); start.setDate(start.getDate() + 1);
  const end = new Date(start); end.setDate(end.getDate() + 1);
  const from = new Date(start.getTime() + offset).toISOString();
  const to = new Date(end.getTime() + offset).toISOString();
  const { data, error } = await supabase.from("booking_requests")
    .select("id,patient_name,patient_phone,status,availability_slots!inner(starts_at)")
    .eq("doctor_id", doctor.id).eq("status", "confirmed")
    .gte("availability_slots.starts_at", from).lt("availability_slots.starts_at", to)
    .order("starts_at", { foreignTable: "availability_slots", ascending: true });
  box.hidden = false;
  if (error) { box.innerHTML = '<h3>مواعيد بكرة</h3><p>تعذر تحميل مواعيد بكرة.</p>'; return; }
  if (!data?.length) {
    box.innerHTML = '<h3>مواعيد بكرة</h3><p>مفيش حجوزات بكرة. كل حاجة تمام.</p>';
    return;
  }
  box.innerHTML = `<h3>مواعيد بكرة (${data.length})</h3>` + data.map(row => `
    <div class="today-row">
      <span class="today-time">${escapeHtml(formatDate(row.availability_slots.starts_at))}</span>
      <span>${escapeHtml(row.patient_name)}</span>
      <a href="tel:${escapeHtml(String(row.patient_phone).replace(/[^0-9+]/g, ""))}">${escapeHtml(row.patient_phone)}</a>
    </div>`).join("");
}

async function renderDoctorNotifications(doctor) {
  const box = $("doctorNotifications");
  if (!box) return;
  const { data, error } = await supabase.from("doctor_notifications")
    .select("id,body,created_at,read_at")
    .eq("doctor_id", doctor.id)
    .order("created_at", { ascending: false }).limit(20);
  if (error) { box.textContent = "تعذر تحميل الإشعارات."; return; }
  if (!data?.length) { box.textContent = "مفيش إشعارات لسه. أي حجز جديد هيظهر هنا فورًا."; return; }
  const unread = data.filter(row => !row.read_at).length;
  box.innerHTML = `<p class="muted">${unread ? unread + " إشعار جديد" : "كله مقروء"}</p>` +
    data.map(row => `
      <article class="doctor-card">
        <p>${escapeHtml(row.body)}</p>
        <p class="muted">${escapeHtml(formatDate(row.created_at))}${row.read_at ? "" : " — جديد"}</p>
      </article>`).join("");
  if (unread) {
    await supabase.from("doctor_notifications")
      .update({ read_at: new Date().toISOString() })
      .eq("doctor_id", doctor.id).is("read_at", null);
  }
}

async function renderDoctorSlots(doctor) {
  const list = $("doctorSlotList");
  if (!list) return;
  list.textContent = "جارٍ تحميل مواعيدك...";
  const { data, error } = await supabase.from("availability_slots")
    .select("id,starts_at,is_available")
    .eq("doctor_id", doctor.id)
    .gt("starts_at", new Date().toISOString())
    .order("starts_at").limit(200);
  if (error) { list.textContent = "تعذر تحميل مواعيدك."; return; }
  if (!data?.length) { list.textContent = "مفيش مواعيد قادمة. أضف مواعيد من الفورم فوق."; return; }
  const { data: bookedRows } = await supabase.from("booking_requests")
    .select("slot_id")
    .eq("doctor_id", doctor.id)
    .eq("status", "confirmed")
    .in("slot_id", data.map(slot => slot.id));
  const booked = new Set((bookedRows || []).map(row => row.slot_id));
  list.innerHTML = data.map(slot => {
    const isBooked = booked.has(slot.id);
    const state = isBooked ? "محجوز عند مريض" : slot.is_available ? "متاح للمرضى" : "مخفي عن المرضى";
    const action = isBooked
      ? '<p class="muted">عشان تخفيه، ألغِ الحجز الأول من طلبات المرضى — الإلغاء بيوصل للمريض.</p>'
      : `<button class="auth-secondary slot-toggle" data-id="${escapeHtml(slot.id)}" data-next="${slot.is_available ? "false" : "true"}" type="button">
        ${slot.is_available ? "إخفاء عن المرضى" : "إظهار للمرضى"}
      </button>`;
    return `
    <article class="doctor-card">
      <p>${escapeHtml(formatDate(slot.starts_at))}</p>
      <p>الحالة: <strong>${state}</strong></p>
      ${action}
      <p class="booking-feedback" aria-live="polite"></p>
    </article>`;
  }).join("");
  list.querySelectorAll(".slot-toggle").forEach(button => button.addEventListener("click", async () => {
    button.disabled = true;
    const feedback = button.closest("article")?.querySelector(".booking-feedback");
    const { error } = await supabase.from("availability_slots")
      .update({ is_available: button.dataset.next === "true" })
      .eq("id", button.dataset.id).eq("doctor_id", doctor.id);
    button.disabled = false;
    if (error) {
      if (feedback) feedback.textContent = String(error.message || "").includes("slot_has_booking")
        ? "الموعد عليه حجز مؤكد. ألغِ الحجز الأول."
        : "تعذر تحديث الموعد.";
      return;
    }
    await renderDoctorSlots(doctor);
  }));
}

/* ------------------------------------------------------------------ *
 * Boot
 * ------------------------------------------------------------------ */

describeFile("providerLicenseFile", "providerFilePreview");
describeFile("pharmacyPermitFile", "pharmacyFilePreview");

async function boot() {
  try {
    const { data: { session } } = await supabase.auth.getSession();
    renderSession(session?.user || null);
  } catch (error) {
    status("تعذر الاتصال بالسيرفر. حدّث الصفحة وحاول تاني.", true);
  }
  supabase.auth.onAuthStateChange((_event, sessionNow) => renderSession(sessionNow?.user || null));
  setAuthMode("login");
  syncProviderTypeFields();
  await Promise.allSettled([loadDoctors(), loadPharmacies(), loadProviderSpecialties()]);
}

void boot();

// Where the confirmation link should land. The site is served from a subpath on
// GitHub Pages, so the origin alone is a 404; keep the path the page was opened on.
function siteRedirectUrl() {
  return location.origin + location.pathname;
}

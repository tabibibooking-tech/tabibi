import { createClient } from "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm";

const supabase = createClient(
  "https://tnesukfeodjxotflxmgf.supabase.co",
  "sb_publishable_zfAzHhpVb64feh8b-DwtYA_UaVttGnN"
);

const $ = (id) => document.getElementById(id);
const status = (message, isError = false) => {
  const el = $("appStatus");
  if (!el) return;
  el.textContent = message;
  el.style.color = isError ? "#a12b2b" : "#145b43";
};
let authMode = "login";
let currentUser = null;

function escapeHtml(value = "") {
  return String(value).replace(/[&<>"']/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
  })[c]);
}
function formatDate(value) {
  return new Intl.DateTimeFormat("ar-EG", {
    weekday: "short", day: "numeric", month: "short",
    hour: "numeric", minute: "2-digit"
  }).format(new Date(value));
}
function setAuthMode(mode) {
  authMode = mode;
  $("signupNameWrap").hidden = mode !== "signup";
  $("authSubmit").textContent = mode === "signup" ? "إنشاء حساب" : "تسجيل الدخول";
  $("authModeLogin").classList.toggle("active", mode === "login");
  $("authModeSignup").classList.toggle("active", mode === "signup");
}
function renderSession(user) {
  currentUser = user;
  $("authForm").hidden = !!user;
  $("signedInPanel").hidden = !user;
  $("signedInEmail").textContent = user?.email || "";
}
async function loadDoctors() {
  const list = $("doctorResults");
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
  const q = $("doctorSearch").value.trim().toLocaleLowerCase("ar");
  const filtered = (data || []).filter((doctor) => {
    const specialties = (doctor.doctor_specialties || [])
      .map((item) => item.specialties?.name_ar || "").join(" ");
    const haystack = [doctor.full_name, doctor.professional_title, doctor.city, doctor.governorate, specialties]
      .filter(Boolean).join(" ").toLocaleLowerCase("ar");
    return !q || haystack.includes(q);
  });
  if (!filtered.length) {
    list.innerHTML = '<div class="empty-state"><strong>لا يوجد أطباء مدرجون حاليًا.</strong><p>لن نعرض بيانات تجريبية أو أسماء غير موثقة. سيتم ظهور الأطباء بعد إدخال بياناتهم والتحقق من تراخيصهم وتفعيل ملفاتهم.</p></div>';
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
    .order("starts_at").limit(20);
  if (error) {
    area.textContent = "تعذر تحميل المواعيد.";
    return;
  }
  if (!data?.length) {
    area.textContent = "لا توجد مواعيد متاحة حاليًا لهذا الطبيب.";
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
    <button class="primary send-booking" type="button">إرسال طلب الحجز</button>
    <p class="booking-feedback" aria-live="polite"></p>`;
  area.querySelector(".send-booking").addEventListener("click", async () => {
    const feedback = area.querySelector(".booking-feedback");
    if (!currentUser) {
      feedback.textContent = "سجّل الدخول أولًا ثم أعد إرسال طلب الحجز.";
      $("authPanel").scrollIntoView({ behavior: "smooth" });
      return;
    }
    const patientName = area.querySelector(".patient-name").value.trim();
    const patientPhone = area.querySelector(".patient-phone").value.trim();
    const note = area.querySelector(".patient-note").value.trim();
    if (patientName.length < 2 || patientPhone.length < 7) {
      feedback.textContent = "اكتب الاسم ورقم هاتف صحيحًا لإرسال الطلب.";
      return;
    }
    const { error: profileError } = await supabase.from("patient_profiles").upsert({
      user_id: currentUser.id, full_name: patientName, phone: patientPhone
    }, { onConflict: "user_id" });
    if (profileError) {
      feedback.textContent = "تعذر حفظ بيانات التواصل. حاول تسجيل الدخول مجددًا.";
      return;
    }
    const { error: bookingError } = await supabase.from("booking_requests").insert({
      slot_id: area.querySelector(".slot-select").value,
      doctor_id: doctor.id,
      patient_user_id: currentUser.id,
      patient_name: patientName,
      patient_phone: patientPhone,
      note: note || null,
      status: "pending"
    });
    if (bookingError) {
      feedback.textContent = bookingError.code === "23505"
        ? "عذرًا، تم طلب هذا الموعد للتو. اختر موعدًا آخر."
        : "لم يتم إرسال الطلب. قد يكون الموعد حُجز بالفعل؛ حدّث المواعيد وحاول مجددًا.";
      return;
    }
    feedback.textContent = "تم إرسال طلبك بنجاح. الطلب قيد مراجعة العيادة ولم يتأكد الموعد بعد.";
    area.querySelector(".send-booking").disabled = true;
  });
}
$("authModeLogin").addEventListener("click", () => setAuthMode("login"));
$("authModeSignup").addEventListener("click", () => setAuthMode("signup"));
$("authForm").addEventListener("submit", async (event) => {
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
      email, password, options: { data: { full_name: fullName } }
    });
    if (error) status(error.message, true);
    else if (data.session) {
      renderSession(data.user);
      status("تم إنشاء الحساب وتسجيل الدخول.");
    } else {
      status("تم إنشاء الحساب. راجع بريدك الإلكتروني لتأكيده، ثم سجّل الدخول.");
    }
  } else {
    const { data, error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) status("تعذر تسجيل الدخول. راجع البريد وكلمة المرور.", true);
    else {
      renderSession(data.user);
      status("تم تسجيل الدخول بنجاح.");
    }
  }
  button.disabled = false;
});
$("signOut").addEventListener("click", async () => {
  const { error } = await supabase.auth.signOut();
  if (error) status("تعذر تسجيل الخروج.", true);
  else status("تم تسجيل الخروج.");
});
$("doctorSearchBtn").addEventListener("click", loadDoctors);
$("doctorSearch").addEventListener("keydown", (event) => {
  if (event.key === "Enter") loadDoctors();
});

async function loadPharmacies() {
  const list = $("pharmacyResults");
  if (!list) return;
  const { data, error } = await supabase.from("pharmacies")
    .select("id,name,phone,address,governorate,city,area,delivery_available")
    .eq("is_active", true).eq("is_verified", true).order("name");
  if (error) { list.textContent = "تعذر تحميل الصيدليات حاليًا."; return; }
  const areaFilter = $("pharmacyArea").value.trim().toLocaleLowerCase("ar");
  const filtered = (data || []).filter(p => !areaFilter ||
    [p.governorate,p.city,p.area,p.address].filter(Boolean).join(" ").toLocaleLowerCase("ar").includes(areaFilter));
  if (!filtered.length) {
    list.innerHTML = '<div class="empty-state">لا توجد صيدليات مشاركة موثقة في هذه المنطقة حتى الآن. يمكنك التسجيل كصيدلية للمشاركة بعد المراجعة.</div>';
    return;
  }
  list.innerHTML = filtered.map(p => `
    <article class="doctor-card">
      <h3>${escapeHtml(p.name)}</h3>
      <p>${escapeHtml([p.area,p.city,p.governorate].filter(Boolean).join("، "))}</p>
      <p>${escapeHtml(p.address)} ${p.delivery_available ? " · التوصيل متاح" : ""}</p>
      <form class="medicine-request-form" data-pharmacy="${p.id}">
        <label>اسم الدواء أو المادة الفعالة</label>
        <input name="medicine" required maxlength="160" placeholder="اكتب اسم الدواء">
        <label>الكمية</label><input name="quantity" type="number" min="1" max="20" value="1" required>
        <button class="primary" type="submit">إرسال طلب توافر</button>
        <p class="request-feedback" aria-live="polite"></p>
      </form>
    </article>`).join("");
  list.querySelectorAll(".medicine-request-form").forEach(form => form.addEventListener("submit", async e => {
    e.preventDefault();
    if (!currentUser) { status("سجّل الدخول أولًا لإرسال طلب الدواء.", true); $("authPanel").scrollIntoView({behavior:"smooth"}); return; }
    const feedback = form.querySelector(".request-feedback");
    const button = form.querySelector("button");
    button.disabled = true;
    const { error: requestError } = await supabase.from("medication_requests").insert({
      patient_user_id: currentUser.id, pharmacy_id: form.dataset.pharmacy,
      medicine_name: form.elements.medicine.value.trim(),
      quantity: Number(form.elements.quantity.value)
    });
    feedback.textContent = requestError ? "تعذر إرسال الطلب. تأكد من تسجيل الدخول وحاول مرة أخرى." : "تم إرسال طلب التوافر. انتظر رد الصيدلية؛ هذا ليس حجزًا أو طلب صرف مؤكدًا.";
    button.disabled = false;
  }));
}
$("pharmacyArea").addEventListener("input", loadPharmacies);
$("pharmacySearchBtn").addEventListener("click", loadPharmacies);
$("pharmacyJoinForm").addEventListener("submit", async e => {
  e.preventDefault();
  if (!currentUser) { status("أنشئ حسابًا أو سجّل الدخول أولًا لتسجيل الصيدلية.", true); $("authPanel").scrollIntoView({behavior:"smooth"}); return; }
  const f = e.currentTarget, b = f.querySelector("button");
  b.disabled = true;
  const { error } = await supabase.from("pharmacies").insert({
    owner_user_id: currentUser.id, name: f.elements.name.value.trim(),
    phone: f.elements.phone.value.trim(), address: f.elements.address.value.trim(),
    governorate: f.elements.governorate.value.trim(), city: f.elements.city.value.trim() || null,
    area: f.elements.area.value.trim(), delivery_available: f.elements.delivery.checked
  });
  $("pharmacyJoinFeedback").textContent = error
    ? "تعذر إرسال التسجيل. قد يكون الحساب مسجلًا بالفعل أو توجد بيانات ناقصة."
    : "وصل طلب تسجيل الصيدلية للمراجعة. لن تظهر للجمهور قبل التحقق والتفعيل.";
  if (!error) f.reset();
  b.disabled = false;
});

const { data: { session } } = await supabase.auth.getSession();
renderSession(session?.user || null);
supabase.auth.onAuthStateChange((_event, sessionNow) => renderSession(sessionNow?.user || null));
await loadDoctors();
await loadPharmacies();
setAuthMode("login");

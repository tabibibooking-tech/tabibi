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
  if (!user) {
    $("adminReview").hidden = true;
    $("patientBookings").hidden = true;
    $("doctorPortal").hidden = true;
  } else {
    void loadAdminDashboard(user);
    void loadUserPortals(user);
  }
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
    .select("id,name,phone,address,governorate,city,area")
    .eq("is_active", true).eq("is_verified", true).order("name");
  if (error) { list.textContent = "تعذر تحميل الصيدليات حاليًا."; return; }
  const areaFilter = $("pharmacyArea").value.trim().toLocaleLowerCase("ar");
  const medicineName = $("medicineSearch")?.value.trim() || "";
  const filtered = (data || []).filter(p => !areaFilter ||
    [p.governorate,p.city,p.area,p.address].filter(Boolean).join(" ").toLocaleLowerCase("ar").includes(areaFilter));
  if (!filtered.length) {
    list.innerHTML = '<div class="empty-state">لا توجد صيدليات مشاركة موثقة في هذه المنطقة حتى الآن.</div>';
    return;
  }
  list.innerHTML = filtered.map(p => {
    const phone = String(p.phone || "").replace(/[^+\\d]/g, "");
    return `
      <article class="doctor-card">
        <h3>${escapeHtml(p.name)}</h3>
        <p>${escapeHtml([p.area,p.city,p.governorate].filter(Boolean).join("، "))}</p>
        <p>${escapeHtml(p.address || "العنوان غير متاح")}</p>
        <p>${medicineName ? "اسأل عن: " + escapeHtml(medicineName) + " — " : ""}اتصل للتأكد من التوافر والسعر مباشرة.</p>
        ${phone ? `<a class="primary call-pharmacy" href="tel:${escapeHtml(phone)}">اتصل بالصيدلية: ${escapeHtml(p.phone)}</a>` : '<p>رقم الهاتف غير متاح حاليًا.</p>'}
      </article>`;
  }).join("");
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
    area: f.elements.area.value.trim()
  });
  $("pharmacyJoinFeedback").textContent = error
    ? "تعذر إرسال التسجيل. قد يكون الحساب مسجلًا بالفعل أو توجد بيانات ناقصة."
    : "وصل طلب تسجيل الصيدلية للمراجعة. لن تظهر للجمهور قبل التحقق والتفعيل.";
  if (!error) f.reset();
  b.disabled = false;
});



async function updateBooking(id, status, button) {
  button.disabled = true;
  const { error } = await supabase.rpc("update_booking_status", {
    p_booking_id: id, p_new_status: status
  });
  if (error) {
    const feedback = button.closest("article")?.querySelector(".booking-feedback");
    if (feedback) feedback.textContent = "تعذر تحديث الطلب. قد تكون حالته تغيرت بالفعل.";
    button.disabled = false;
    return;
  }
  await loadUserPortals(currentUser);
}
async function loadUserPortals(user) {
  const patientPanel = $("patientBookings");
  const patientList = $("patientBookingList");
  patientPanel.hidden = false;
  patientList.textContent = "جارٍ تحميل طلباتك...";
  const { data: patientRows, error: patientError } = await supabase.from("booking_requests")
    .select("id,patient_name,patient_phone,status,note,created_at,doctors(full_name,professional_title),availability_slots(starts_at,ends_at)")
    .eq("patient_user_id", user.id).order("created_at", {ascending:false}).limit(30);
  if (patientError) patientList.textContent = "تعذر تحميل سجل الحجوزات.";
  else if (!patientRows?.length) patientList.textContent = "لا توجد طلبات حجز مرتبطة بحسابك حتى الآن.";
  else {
    patientList.innerHTML = patientRows.map(b => `
      <article class="doctor-card">
        <h3>${escapeHtml(b.doctors?.full_name || "طبيب")}</h3>
        <p>${escapeHtml(b.doctors?.professional_title || "")}</p>
        <p>الموعد: ${escapeHtml(b.availability_slots?.starts_at ? formatDate(b.availability_slots.starts_at) : "غير متاح")}</p>
        <p>حالة الطلب: <strong>${escapeHtml(({pending:"قيد المراجعة",confirmed:"مؤكد",cancelled:"ملغي",completed:"مكتمل"})[b.status] || b.status)}</strong></p>
        ${b.status === "pending" ? '<button class="auth-secondary cancel-patient" type="button">إلغاء الطلب</button>' : ""}
        <p class="booking-feedback" aria-live="polite"></p>
      </article>`).join("");
    patientList.querySelectorAll(".cancel-patient").forEach((button,i) =>
      button.addEventListener("click", () => updateBooking(patientRows[i].id,"cancelled",button)));
  }

  const { data: doctor, error: doctorError } = await supabase.from("doctors")
    .select("id,full_name,is_active,license_verified").eq("user_id", user.id).maybeSingle();
  const doctorPanel = $("doctorPortal");
  if (doctorError || !doctor) { doctorPanel.hidden = true; return; }
  doctorPanel.hidden = false;
  if (!doctor.is_active || !doctor.license_verified) {
    $("doctorBookingList").textContent = "ملف الطبيب قيد مراجعة الإدارة والتحقق من الترخيص. ستظهر أدوات إدارة المواعيد بعد الاعتماد.";
    $("slotCreateForm").hidden = true;
    return;
  }
  $("slotCreateForm").hidden = false;
  const { data: doctorRows, error: doctorBookingsError } = await supabase.from("booking_requests")
    .select("id,patient_name,patient_phone,note,status,created_at,availability_slots(starts_at,ends_at)")
    .eq("doctor_id", doctor.id).order("created_at",{ascending:false}).limit(50);
  const list = $("doctorBookingList");
  if (doctorBookingsError) { list.textContent = "تعذر تحميل طلبات المرضى."; return; }
  if (!doctorRows?.length) { list.textContent = "لا توجد طلبات حجز حتى الآن."; return; }
  list.innerHTML = doctorRows.map(b => `
    <article class="doctor-card">
      <h3>${escapeHtml(b.patient_name)}</h3>
      <p>الهاتف: <a href="tel:${escapeHtml(String(b.patient_phone).replace(/[^+\\d]/g,""))}">${escapeHtml(b.patient_phone)}</a></p>
      <p>الموعد: ${escapeHtml(b.availability_slots?.starts_at ? formatDate(b.availability_slots.starts_at) : "غير متاح")}</p>
      <p>ملاحظة: ${escapeHtml(b.note || "—")}</p>
      <p>الحالة: <strong>${escapeHtml(({pending:"قيد المراجعة",confirmed:"مؤكد",cancelled:"ملغي",completed:"مكتمل"})[b.status] || b.status)}</strong></p>
      ${b.status === "pending" ? '<button class="primary doctor-confirm" type="button">تأكيد الموعد</button><button class="auth-secondary doctor-cancel" type="button">إلغاء الطلب</button>' : ""}
      ${b.status === "confirmed" ? '<button class="auth-secondary doctor-complete" type="button">تسجيل كمكتمل</button><button class="auth-secondary doctor-cancel" type="button">إلغاء الموعد</button>' : ""}
      <p class="booking-feedback" aria-live="polite"></p>
    </article>`).join("");
  list.querySelectorAll(".doctor-confirm").forEach((button,i) => button.addEventListener("click",()=>updateBooking(doctorRows[i].id,"confirmed",button)));
  list.querySelectorAll(".doctor-cancel").forEach(button => {
    const card=button.closest("article"), i=[...list.children].indexOf(card);
    button.addEventListener("click",()=>updateBooking(doctorRows[i].id,"cancelled",button));
  });
  list.querySelectorAll(".doctor-complete").forEach(button => {
    const card=button.closest("article"), i=[...list.children].indexOf(card);
    button.addEventListener("click",()=>updateBooking(doctorRows[i].id,"completed",button));
  });
}
$("slotCreateForm").addEventListener("submit", async event => {
  event.preventDefault();
  const f=event.currentTarget, button=f.querySelector("button[type=submit]"), feedback=$("slotCreateFeedback");
  const {data:doctor}=await supabase.from("doctors").select("id,is_active,license_verified").eq("user_id",currentUser.id).single();
  if(!doctor || !doctor.is_active || !doctor.license_verified){feedback.textContent="لا يمكن إضافة مواعيد قبل اعتماد ملف الطبيب.";return;}
  const starts=new Date(f.elements.startsAt.value), ends=new Date(f.elements.endsAt.value);
  if(Number.isNaN(starts.getTime()) || Number.isNaN(ends.getTime()) || starts<=new Date() || ends<=starts){feedback.textContent="اختر بداية مستقبلية ونهاية بعد البداية.";return;}
  button.disabled=true;
  const {error}=await supabase.from("availability_slots").insert({doctor_id:doctor.id,starts_at:starts.toISOString(),ends_at:ends.toISOString(),is_available:true});
  feedback.textContent=error?"تعذر إضافة الموعد. راجع الوقت وحاول مرة أخرى.":"تمت إضافة الموعد المتاح.";
  if(!error) f.reset();
  button.disabled=false;
});

async function loadProviderSpecialties() {
  const select = $("providerSpecialty");
  if (!select) return;
  const { data, error } = await supabase.from("specialties").select("id,name_ar").eq("is_active", true).order("name_ar");
  if (error) { $("providerApplyFeedback").textContent = "تعذر تحميل التخصصات. يمكنك إعادة المحاولة لاحقًا."; return; }
  select.innerHTML = '<option value="">اختر التخصص</option>' + (data || []).map(s =>
    '<option value="' + escapeHtml(s.id) + '">' + escapeHtml(s.name_ar) + '</option>'
  ).join("");
}
async function loadAdminDashboard(user) {
  const panel = $("adminReview");
  if (!panel) return;
  const { data: admin } = await supabase.from("platform_admins").select("user_id").eq("user_id", user.id).maybeSingle();
  if (!admin) { panel.hidden = true; return; }
  panel.hidden = false;
  const list = $("providerApplications");
  list.textContent = "جارٍ تحميل طلبات مقدمي الخدمة...";
  const { data, error } = await supabase.from("provider_applications")
    .select("id,provider_type,display_name,professional_title,phone,governorate,city,area,address,bio,status,created_at,specialty_id,specialties(name_ar)")
    .in("status", ["pending","needs_info"]).order("created_at");
  if (error) { list.textContent = "تعذر تحميل الطلبات. راجع صلاحيات الإدارة."; return; }
  if (!data?.length) { list.textContent = "لا توجد طلبات جديدة للمراجعة."; return; }
  list.innerHTML = data.map(a => `
    <article class="doctor-card">
      <h3>${escapeHtml(a.display_name)} — ${a.provider_type === "doctor" ? "طبيب" : "منشأة طبية"}</h3>
      <p>${escapeHtml([a.professional_title,a.specialties?.name_ar].filter(Boolean).join(" • "))}</p>
      <p>${escapeHtml([a.phone,a.governorate,a.city,a.area,a.address].filter(Boolean).join(" — "))}</p>
      <p>${escapeHtml(a.bio || "")}</p>
      <p class="muted">تاريخ التسجيل: ${escapeHtml(formatDate(a.created_at))}</p>
      <button class="primary approve-provider" data-id="${escapeHtml(a.id)}" type="button">اعتماد ونشر بعد التحقق</button>
      <button class="auth-secondary reject-provider" data-id="${escapeHtml(a.id)}" type="button">رفض الطلب</button>
      <p class="booking-feedback" aria-live="polite"></p>
    </article>`).join("");
  list.querySelectorAll(".approve-provider").forEach(button => button.addEventListener("click", () => approveProvider(button.dataset.id, button)));
  list.querySelectorAll(".reject-provider").forEach(button => button.addEventListener("click", () => rejectProvider(button.dataset.id, button)));
}
async function approveProvider(id, button) {
  const card = button.closest("article");
  const feedback = card.querySelector(".booking-feedback");
  button.disabled = true;
  const { data: a, error: readError } = await supabase.from("provider_applications").select("*").eq("id", id).single();
  if (readError || !a) { feedback.textContent = "تعذر قراءة الطلب."; button.disabled = false; return; }
  let publishError = null;
  if (a.provider_type === "doctor") {
    const { data: doctor, error } = await supabase.from("doctors").insert({
      user_id: a.user_id, full_name: a.display_name, professional_title: a.professional_title || "طبيب",
      governorate: a.governorate, city: a.city, phone_public: a.phone, bio: a.bio,
      is_active: true, license_verified: true
    }).select("id").single();
    publishError = error;
    if (!error && a.specialty_id) {
      const { error: specialtyError } = await supabase.from("doctor_specialties").insert({ doctor_id: doctor.id, specialty_id: a.specialty_id });
      publishError = specialtyError;
    }
  } else {
    const { error } = await supabase.from("clinics").insert({
      owner_user_id: a.user_id, name: a.display_name, slug: "provider-" + a.id.slice(0,8),
      address: a.address, city: [a.city,a.area].filter(Boolean).join(" - "), phone: a.phone,
      is_active: true, is_verified: true
    });
    publishError = error;
  }
  if (publishError) { feedback.textContent = "لم يتم النشر: " + publishError.message; button.disabled = false; return; }
  const { error: updateError } = await supabase.from("provider_applications").update({status:"approved",reviewed_at:new Date().toISOString(),updated_at:new Date().toISOString()}).eq("id",id);
  if (updateError) { feedback.textContent = "تم إنشاء الملف لكن تعذر تحديث حالة الطلب؛ راجع السجل الإداري."; button.disabled = false; return; }
  feedback.textContent = "تم اعتماد الملف ونشره.";
  await loadAdminDashboard(currentUser);
  await loadDoctors();
}
async function rejectProvider(id, button) {
  button.disabled = true;
  const { error } = await supabase.from("provider_applications").update({status:"rejected",reviewed_at:new Date().toISOString(),updated_at:new Date().toISOString()}).eq("id",id);
  if (error) { button.closest("article").querySelector(".booking-feedback").textContent = "تعذر تحديث حالة الطلب."; button.disabled = false; return; }
  await loadAdminDashboard(currentUser);
}
$("providerType").addEventListener("change", () => {
  $("providerProfessionalTitleWrap").hidden = $("providerType").value !== "doctor";
  $("providerSpecialtyWrap").hidden = $("providerType").value !== "doctor";
  $("providerSpecialty").required = $("providerType").value === "doctor";
});
$("providerApplicationForm").addEventListener("submit", async event => {
  event.preventDefault();
  const feedback = $("providerApplyFeedback");
  if (!currentUser) { feedback.textContent = "سجّل الدخول أولًا لتقديم طلب الانضمام."; $("authPanel").scrollIntoView({behavior:"smooth"}); return; }
  const f = event.currentTarget, button = f.querySelector("button[type=submit]");
  button.disabled = true;
  const payload = {
    user_id: currentUser.id, provider_type: f.elements.providerType.value,
    display_name: f.elements.displayName.value.trim(),
    professional_title: f.elements.professionalTitle.value.trim() || null,
    specialty_id: f.elements.specialtyId.value || null,
    phone: f.elements.phone.value.trim(), governorate: f.elements.governorate.value.trim(),
    city: f.elements.city.value.trim() || null, area: f.elements.area.value.trim() || null,
    address: f.elements.address.value.trim(), bio: f.elements.bio.value.trim() || null
  };
  const { error } = await supabase.from("provider_applications").insert(payload);
  feedback.textContent = error
    ? (error.code === "23505" ? "لديك طلب تسجيل سابق بالفعل. تواصل مع إدارة المنصة لمتابعته." : "تعذر إرسال الطلب. راجع البيانات وحاول مرة أخرى.")
    : "تم استلام طلبك بنجاح. سيظل مخفيًا عن الجمهور حتى مراجعة البيانات والتحقق من الترخيص واعتماده.";
  if (!error) f.reset();
  button.disabled = false;
  $("providerType").dispatchEvent(new Event("change"));
});

const { data: { session } } = await supabase.auth.getSession();
renderSession(session?.user || null);
supabase.auth.onAuthStateChange((_event, sessionNow) => renderSession(sessionNow?.user || null));
await loadDoctors();
await loadPharmacies();
await loadProviderSpecialties();
$("providerType").dispatchEvent(new Event("change"));
setAuthMode("login");

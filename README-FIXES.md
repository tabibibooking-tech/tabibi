# إصلاحات طبيبي بوكينج — ١٠ ديسمبر ٢٠٢٦

هذا الملف يشرح: إيه اللي اتغيّر، وإيه اللي لازم تعمله أنت بنفسك، وبأي ترتيب.
English version below.

---

## الجزء الأول: إيه اللي اتصلّح في الكود

| المشكلة | اللي اتعمل |
|---|---|
| مفيش حد يقدر يخلّص التسجيل في قعدة واحدة: بعد إنشاء الحساب بيطلب تأكيد بريد، والابن اللي بيتأكد بعد ما يملأ ١٠ خانات | تنبيه واضح **في أول النموذج** إن لازم حساب وتسجيل دخول، والنموذج مقفول لحد ما تسجّل الدخول. ولو تأكيد البريد شغّال، بيظهر صندوق يقول "راجع بريدك" مع زر **إعادة إرسال رابط التأكيد**، بدل رسالة صامتة. وبعد الدخول الصفحة بترجع بك تلقائيًا للنموذج. |
| مفيش رقم ترخيص ولا صورة ترخيص، مع إن الصفحة بتوعد بالتحقق | أضفت **رقم الترخيص** و**رفع صورة الترخيص** (JPG/PNG/PDF، أقل من ٥ ميجا) لنموذج الطبيب/العيادة/المستشفى، و**رقم ترخيص الصيدلية + صورة الرخصة + إقرار** لنموذج الصيدلية. الصور بتتخزن في مساحة **خاصة** (bucket اسمه `provider-licenses`)، كل حساب في فولدر باسمه. |
| الاعتماد بينشر الملف ويعلّم "تم التحقق" أوتوماتيك من غير أي مراجعة | زر الاعتماد **مقفول** لحد ما تعلّم إنك راجعت صورة الترخيص. والاعتماد نفسه بقى عملية واحدة في قاعدة البيانات بترفض النشر لو مفيش رقم ترخيص. |
| مفيش حاجة تقولك إن في طلب وصل | **شريط في لوحة المراجعة** بيقول كام طلب مستني (بيتحدث كل دقيقة)، ولوحة المراجعة بقت تشمل **طلبات الصيدليات** كمان — مش محتاج تدخل جدول من Table Editor. |
| المتقدم مش عارف طلبه اتعمل فيه إيه | صفحة جديدة **status.html** ("حالة طلبك"): بتعرض الحالة (قيد المراجعة / معتمد / مرفوض / محتاج توضيح)، رقم الترخيص اللي بعته، الصورة اللي رفعها، وملاحظة المراجعة، وزرار "عدّل وابعت تاني" لو الطلب مرفوض. |
| زرار الصيدلية على الموبايل كان نصه متغطي بكارت البحث | اتصلّح. الكارت بقى تحت الأزرار مش فوقها. |
| `\n` مكتوبة باين في آخر الصفحة | اتشالت. |
| نموذج الانضمام كان طبيب أو عيادة بس، مع إن أسعار المستشفيات منشورة | بقى فيه اختيار **مستشفى** (وبيتنشر في نفس جدول المنشآت). |
| الزائر اللي مش مسجّل دخول مش بيشوف مواعيد | السبب كان سياسة قراءة على جدول المواعيد بترجع لجدول الحجوزات اللي الزائر ممنوع يقراه، فالسيرفر كان بيرفض الطلب كله. اتصلحت في ملف SQL الجديد. |

الملفات:

- **جديد**: `status.html`، `status.js`، `sb.js`، `supabase/migrations/202612100001_provider_licensing_and_applicant_status.sql`، و`README-FIXES.md` (الملف ده).
- **مستبدل**: `index.html`، `app.js`، `doctors.html`، `pharmacies.html`، `ADMIN_SETUP.md`، `SUPABASE_SETUP.md`.
- **زي ما هو**: `privacy.html`، `terms.html`، `robots.txt`، `sitemap.xml`، ملفات الـ workflow.

---

## الجزء التاني: اللي لازم تعمله أنت — بالترتيب

**١) شغّل ملف SQL (٥ دقايق، وهو الأهم)**
Supabase → **SQL Editor** → **New query** → الصق محتوى الملف
`supabase/migrations/202612100001_provider_licensing_and_applicant_status.sql` كله → **Run**.
لازم تطلع "Success. No rows returned". الملف آمن لو شغّلته مرتين، ومبيمسحش أي بيانات.
لو مفتحتهوش، الحقول الجديدة هتشتغل لكن الحفظ هيقول لك "السيرفر محتاج تحديث قاعدة البيانات".

**٢) اتأكد من مساحة التخزين**
Supabase → **Storage**: لازم تلاقي bucket اسمه `provider-licenses` و **Private**. الملف عمله لك. لو مش موجود، شغّل الجزء الأخير من ملف SQL تاني.

**٣) قرار واحد: تأكيد البريد**
Supabase → **Authentication** → **Sign In / Providers** → **Email** → خيار **Confirm email**.
- لو سيبته شغّال: الطبيب بيسجل، بيستلم رسالة، لازم يفتحها ويأكد، وبعدها يسجّل دخول. الموقع بقى بيشرح ده وبيسمح يبعت الرابط تاني، بس لسه مش "قعدة واحدة".
- لو قفلته: بعد إنشاء الحساب بيدخل على طول ويكمّل النموذج في نفس القعدة. **ده اللي أنصح بيه** في مرحلة إدخال أول أطباء وصيدليات، وتقدر تشغّله تاني بعدين.

**٤) اتأكد إنك أدمن**
لو مكنتش عملت الخطوة دي قبل كده: `ADMIN_SETUP.md` (إدخال واحد في SQL بعد ما تجيب الـ UUID بتاعك). من غيرها لوحة المراجعة مش هتظهر.

**٥) ارفع الملفات على GitHub**
الملفات المستبدلة فوق + الملفات الجديدة (`status.html`، `status.js`، `sb.js`، والملف الجديد في `supabase/migrations/`).
الـ workflow هيعمل نشر تلقائي بعد الـ push.

**٦) اختياري — إيميل يوصلك مع كل طلب جديد (٥ دقايق، ومحتاج مفتاح من عندك)**
من غير أي حاجة، هتشوف الشريط لما تفتح الموقع. لو عايز إيميل فورًا:
1. اعمل حساب مجاني على resend.com، وأكد الدومين أو الإيميل اللي هتبعت منه، واعمل **API Key**.
2. Supabase → **Database** → **Webhooks** → **Create a new hook**.
3. Table: `provider_applications`، Events: `INSERT`.
4. Type: **HTTP Request**، Method: `POST`، URL: `https://api.resend.com/emails`.
5. HTTP Headers: `Authorization: Bearer <المفتاح>` و`Content-Type: application/json`.
6. Body (JSON) فيه `from` و`to` (إيميلك) و`subject` ثابت. مثال:
   `{"from":"tabibi@yourdomain.com","to":"you@example.com","subject":"طلب انضمام جديد على طبيبي","text":"في طلب جديد مستني المراجعة."}`
7. Save، وبعدها اعمل طلب تجريبي وشوف الإيميل.
ده الاختيار الوحيد من غير سيرفر. المفتاح ده سرك، ميتحطش في الكود.

**٧) الفلوس — مش مطلوب دلوقتي**
الموقع مبيعملش أي تحصيل، والصفحات بتقول كده. لما تحب تحصّل اشتراك ١٠٠ جنيه، محتاج حساب دفع بإسمك (Paymob أو Fawry أو InstaPay) — قرار منفصل ومش شرط للإطلاق.

---

## الجزء التالت: اللي مقدرتش أعمله

- مقدرش أغيّر إعدادات Supabase بتاعتك، ولا أعمل حسابات، ولا أنشر، ولا أعمل push على الريبو.
- مقدرش أتحقق من ترخيص حقيقي — المراجعة والاعتماد بيفضلوا قرارك أنت.
- إيميل التنبيه محتاج مفتاح من مزوّد إيميل عندك (خطوة ٦).
- ملف SQL لازم يتشغّل الأول قبل ما الحقول الجديدة تحفظ.

## اللي اتجرّب فعلاً

اتفتح الموقع محليًا في متصفح حقيقي على عرض ٣٩٠ بكسل (موبايل) و١٢٨٠ (ديسكتوب):
- الزائر مش المسجّل: النموذجان مقفولين (١٣ خانة)، الزرار بيوديه لتسجيل الدخول ويفتح تبويب "حساب جديد" صح، البحث في التخصصات شغّال، الكومنت/الكونسول نظيف، مفيش `\n` باين، مفيش سكرول أفقي، وزرار الصيدلية ظاهر كامل.
- مسجّل دخول: النموذج بيفتح، رفع صورة ترخيص شغّال، والطلب بيتبعت بـ **رقم الترخيص** (وبيحوّل الأرقام العربي لإنجليزي) ومسار الصورة. ونموذج الصيدلية بيبعت رقم الرخصة والإقرار.
- أدمن: اللوحة بتظهر بالطلبات، الاعتماد مرفوض قبل تعليم "راجعت الترخيص"، وبعدها بينادي عملية الاعتماد الصح، والرفض بيسجل السبب.
- صفحة حالة الطلب: بتعرض الطلب المرفوض بملاحظة المراجعة وزرار الإعادة، وطلب الصيدلية، والحالة الفاضية.
- ملف SQL نفسه اتجرّب على قاعدة PostgreSQL 16 نضيفة (بمحاكاة لـ auth و storage بتوع Supabase): ٢١ فحص كلهم نجحوا — الملف بيشتغل مرتين ورا بعض، والسياسة القديمة كانت فعلًا بتمنع الزائر (اتأكدنا من الخطأ)، وبعد الإصلاح الزائر بيقرأ المواعيد، والاعتماد من غير ترخيص بيترفض، والأدمن بس اللي بيعتمد، والمتقدم بيشوف طلبه بس ومش بيقدر يعدّل طلب معتمد، والصيدلية بتتفعل وبتترفض وبيتسجل سبب الرفض.
- اللي متأكدش منه: تنفيذ الملف على قاعدتك الحقيقية (اللي فيها جداول اتعملت من الداشبورد)، ورفع صورة حقيقية على التخزين — دول محتاجين خطوتين ١ و٢ فوق.

---

# English

## What changed

1. **One-sitting signup.** The join form now shows a login gate at the top and stays locked until the visitor has an account. If Supabase still requires email confirmation, the page says so and offers a resend button instead of a silent dead end, and returns the visitor to the form after login.
2. **License collected.** Doctor/clinic/hospital form: license number (required) plus license photo upload (JPG/PNG/PDF, max 5 MB). Pharmacy form: pharmacy license number, optional permit photo, and a required attestation. Files go to a **private** storage bucket `provider-licenses`, one folder per account.
3. **Approval means something.** The approve button is disabled until the admin ticks "I reviewed the license photo". Approval is now one database function that refuses to publish without a license number, and records who checked it and when.
4. **He learns about applications.** The review panel shows a live count of pending applications (refreshes every minute) and now includes pharmacy registrations, so nothing needs the table editor.
5. **Applicants can see their status.** New `status.html`: pending / approved / rejected / needs-info, the license number and photo they submitted, the reviewer's note, and a "fix and resubmit" button for a rejected application.
6. **Phone overlap fixed** (the search card no longer covers the pharmacy button), **stray `\n` removed**, **hospital option added**.
7. **Logged-out visitors can read slots again.** A policy on `availability_slots` referenced `booking_requests`, which anonymous visitors may not read, so the whole request failed with "permission denied". Rebuilt in the new SQL file.

## What you must do, in order

1. **Run the SQL** in Supabase → SQL Editor (the new file under `supabase/migrations/`). Idempotent, additive, deletes nothing. Without it the new fields cannot save.
2. **Check Storage** has a private bucket named `provider-licenses`.
3. **Decide on email confirmation** (Authentication → Sign In / Providers → Email). Turning "Confirm email" off is what makes signup truly one sitting; recommend it while onboarding the first doctors and pharmacies.
4. **Make sure you are an admin** (`ADMIN_SETUP.md`), otherwise the review panel stays hidden.
5. **Push the files** to GitHub (replaced + new files listed above).
6. **Optional: email alerts** via Resend + a Supabase Database Webhook on `provider_applications` INSERT (exact steps in the Arabic section, step 6). This is the only no-server option and needs your own API key.
7. **Payments: nothing to do now.** No online collection exists and the pages say so. Charging the 100 EGP subscription later needs a payment account in your name.

## What I could not do

Change your Supabase Auth settings, create accounts, deploy, or push. Verify a real license. Send email without your provider key.

## What was tested

Local browser runs at 390px and 1280px: signed-out gate (all 13 fields locked), gate buttons opening the right auth tab, specialty search, signed-in form submit with a license upload and the exact insert payload (license number normalised from Arabic-Indic digits), pharmacy submit with license + attestation, admin panel with approve gating and the correct RPC payloads, reject with a reason, and the applicant status page. Console clean on every page, no horizontal scroll, no stray `\n`, pharmacy button fully visible.
The SQL file was also executed against a clean PostgreSQL 16 instance with stub `auth` and `storage` schemas: 21 checks passed. It runs twice in a row without error, the old slot policy really does deny an anonymous visitor (reproduced), the rebuilt policies let that visitor read future slots, approval without a license number is refused, a non-admin cannot approve, an applicant sees only their own application and cannot edit an approved one, and pharmacy approve/reject works with the rejection note stored.

Not verified: running it against your real database (which has tables created from the dashboard) and a real upload to your storage — those need steps 1 and 2.

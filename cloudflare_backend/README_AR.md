# خادم المغرب+ على Cloudflare — دليل الإعداد

هذا المجلد بديل Cloudflare لخادم Firebase Functions وFirestore فقط. لا يحذف Firebase Messaging من التطبيق؛ يظل Firebase مستخدماً لإشعارات الهاتف، بينما تنتقل بيانات المباريات والكاش والمهام المجدولة إلى Cloudflare.

## قبل البدء

- تحتاج إلى حساب Cloudflare وخطة Workers Free.
- تحتاج إلى حساب GitHub الذي يحتوي مستودع مشروع المغرب+.
- تحتاج إلى مفتاح API-Football صالح. الخطة المجانية المنشورة حالياً تسمح بـ100 طلب يومياً و10 طلبات في الدقيقة؛ الخادم يضع سقفاً داخلياً 75 طلباً يومياً و8 في الدقيقة لحفظ هامش أمان.
- لا تضع أي مفتاح أو ملف خدمة خاص في ملفات المشروع أو GitHub.

## 1. إنشاء قاعدة D1

1. افتح `https://dash.cloudflare.com/` وسجّل الدخول. إذا كان إنشاء الحساب أو الموافقة على الشروط يتطلب صاحب الحساب، اطلب من ولي أمرك/صاحب الحساب إتمامه.
2. افتح **Workers & Pages** ثم **D1 SQL Database** (قد تظهر ضمن Storage & databases).
3. اضغط **Create database**.
4. الاسم: `morocco-plus-db`.
5. بعد الإنشاء افتح تفاصيل القاعدة وانسخ **Database ID**.
6. افتح الملف `cloudflare_backend/wrangler.jsonc` داخل مستودع GitHub، واستبدل النص `REPLACE_WITH_D1_DATABASE_ID` بالمعرّف الذي نسخته. لا تغيّر `database_name` ولا `binding`.

## 2. إنشاء Worker مبدئي وتجهيز GitHub

1. من لوحة Cloudflare افتح **Workers & Pages → Create application → Create Worker**.
2. سمِّ الـ Worker بالضبط `morocco-plus-api`، ثم انشر قالب البداية (Hello World). هذا ينشئ اسم الـ Worker أولاً؛ الكود الحقيقي سيحل محله عند تشغيل GitHub Actions.
3. ارفع مجلد `cloudflare_backend` وملف `.github/workflows/deploy-cloudflare.yml` إلى المستودع الحالي في GitHub مع بقية المشروع.
4. في Cloudflare افتح **My Profile → API Tokens → Create Token**.
5. أنشئ Token مخصصاً بصلاحيات تكفي لنشر الـ Worker الموجود وتطبيق D1 migrations: **Workers Scripts: Edit** (أو دور Workers Editor للـ Worker) و **D1: Edit/Write**، مع Account scope للحساب الصحيح. لا تستخدم Global API Key.
6. من Cloudflare انسخ **Account ID**.
7. في GitHub افتح المستودع ثم **Settings → Secrets and variables → Actions → New repository secret**، وأضف:
   - `CLOUDFLARE_API_TOKEN` = التوكن الذي أنشأته.
   - `CLOUDFLARE_ACCOUNT_ID` = Account ID.
8. افتح **Actions** في GitHub وشغّل `Deploy Morocco+ Cloudflare Backend` عبر **Run workflow**. يجب أن ينتهي كل من D1 migrations وDeploy Worker بنجاح.
9. بعد النشر يظهر عنوان شبيه بـ `https://morocco-plus-api.<your-subdomain>.workers.dev`. انسخ العنوان كاملاً دون `/` في النهاية.

## 3. إضافة أسرار الخادم في Cloudflare

من Cloudflare افتح **Workers & Pages → morocco-plus-api → Settings → Variables and Secrets → Add**. أضف العناصر التالية كنوع **Secret** (لا تستخدم Plaintext Variable):

- `API_FOOTBALL_KEY`: مفتاح API-Football الحقيقي.
- `FCM_SERVICE_ACCOUNT_JSON`: كامل محتوى ملف JSON لحساب الخدمة من مشروع Firebase.
- `ADMIN_TOKEN`: كلمة طويلة عشوائية للاستخدام في المزامنة اليدوية فقط.

لإنشاء ملف حساب خدمة FCM:

1. افتح مشروع Firebase الحالي نفسه.
2. اضغط الترس بجانب Project Overview ثم **Project settings → Service accounts**.
3. اتبع إجراء إنشاء مفتاح خاص جديد، واحفظ ملف JSON بأمان على جهازك.
4. فعّل **Firebase Cloud Messaging API (V1)** للمشروع، وتأكد أن حساب الخدمة لديه صلاحية إرسال رسائل FCM (Firebase Cloud Messaging API Admin).
5. افتح ملف JSON محلياً وانسخ محتواه كاملاً إلى قيمة Secret باسم `FCM_SERVICE_ACCOUNT_JSON` داخل Cloudflare فقط. لا ترسله في المحادثة ولا ترفعه إلى GitHub ولا تشاركه مع أي شخص.

بعد إضافة أو تغيير Secrets، اضغط **Deploy** إذا طلبت لوحة Cloudflare ذلك.

## 4. مزامنة أولية واختبار الخادم

اختبار الصحة:

`https://YOUR-WORKER.workers.dev/?path=health`

النتيجة المطلوبة تتضمن:

`{"ok":true,"service":"Morocco+","backend":"Cloudflare Workers + D1","database":"connected"}`

لإجراء مزامنة أولى للمواعيد مباشرة، أرسل طلب POST إلى:

`https://YOUR-WORKER.workers.dev/_admin/sync`

مع Header:

`Authorization: Bearer YOUR_ADMIN_TOKEN`

يمكن استخدام أداة API موثوقة أو واجهة الاختبار في لوحة Worker. لا تضع ADMIN_TOKEN في رابط URL.

تعمل المهام تلقائياً بعد النشر:
- كل 5 دقائق: متابعة المباريات المغربية الحية وإرسال أحداث المباراة والتذكيرات.
- كل 12 ساعة: مزامنة مباريات الأيام الثلاثة القادمة.

أوقات Cron لدى Cloudflare محسوبة بتوقيت UTC؛ كود المزامنة يحسب تاريخ المغرب باستخدام `Africa/Casablanca`.

## 5. ربط APK بعنوان Cloudflare

من GitHub افتح **Settings → Secrets and variables → Actions → Variables** أو Secrets وأضف:

- `API_BASE_URL` = عنوان Worker، مثال `https://morocco-plus-api.example.workers.dev` من دون `/` أخيرة.

اترك قيم Firebase الحالية كما هي لأن الإشعارات ما زالت تستخدم Firebase Messaging:
- `FB_API_KEY`
- `FB_APP_ID`
- `FB_SENDER_ID`
- `FB_PROJECT_ID`

لا تضف `API_FOOTBALL_KEY` أو `FCM_SERVICE_ACCOUNT_JSON` إلى GitHub؛ مكانهما Cloudflare Worker Secrets فقط.

بعد حفظ `API_BASE_URL` افتح **Actions → Build APK → Run workflow**. هذا هو البناء الوحيد المطلوب لتغيير عنوان الخادم داخل التطبيق. بعده يمكن تحديث Worker وقاعدة D1 دون إعادة بناء APK ما دام عنوان Worker لم يتغير.

## 6. حدود مجانية مهمة

وفق صفحات Cloudflare الرسمية وقت إعداد هذا المشروع:
- Workers Free: حتى 100,000 طلب يومياً، و10 ms CPU لكل استدعاء، و5 Cron Triggers لكل الحساب.
- D1 Free: حتى 5 ملايين صف مقروء يومياً، و100 ألف صف مكتوب يومياً، و5 GB تخزين إجمالي للحساب؛ الحد الأقصى لقاعدة D1 واحدة على الخطة المجانية 500 MB.
- عند تجاوز حدود الخطة المجانية قد تُرفض عمليات إضافية حتى إعادة ضبط الحصة. لا يعني ذلك أن الخدمة بلا حدود أو ضمان عمل إلى الأبد.
- حد API-Football المجاني 100 طلب يومياً و10 طلبات في الدقيقة؛ ولذلك لا يستطيع أي خادم تجاوز سقف مزود المباريات بمجرد استضافته على Cloudflare.
- المراقبة الآلية هنا تعمل كل 5 دقائق لتقليل استهلاك API-Football؛ لا تعد بتحديث كل ثانية.

## 7. ما الذي تم نقله وما الذي بقي؟

تم نقل Proxy API، تخزين الكاش، عدادات الحصة، تتبع المباريات الحية، مزامنة المباريات القادمة والتذكيرات إلى Cloudflare Workers + D1. بقي Firebase Messaging لإدارة اشتراكات Topics على الهاتف، ويستخدم الخادم FCM HTTP v1 لإرسال الإشعارات. لا تحتاج Cloud Functions أو Firestore أو خطة Firebase Blaze لهذا الخادم الجديد.

## استكشاف الأخطاء

- `404`: تأكد أن عنوان Worker صحيح وأن النشر نجح.
- `503 D1 database is not connected`: راجع Database ID والـ binding `DB` وشغّل workflow مجدداً.
- `API_FOOTBALL_KEY` missing أو رفض المزود: راجع Secret على Worker.
- `FCM OAuth error` أو `FCM send failed`: راجع `FCM_SERVICE_ACCOUNT_JSON` وتفعيل FCM API وصلاحية الحساب. يمكن لجلب المباريات أن يعمل حتى لو فشل FCM، لكن الإشعارات لن تعمل.
- `429`: بلغ الخادم حد الحماية الداخلي أو مزود البيانات؛ انتظر تجدد الحصة ولا تكرر التحديث بسرعة.

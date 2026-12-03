# المغرب+ | Morocco+

هذا المشروع مكوّن من تطبيق Flutter وخادم Firebase منفصل. **بناء APK لا ينشر الخادم تلقائيًا**؛ يجب نشر Cloud Functions أولًا، وإلا سيظهر خطأ 404 عند طلب البيانات.

## 1) ما الفرق بين القيم الثلاث؟

| الاسم | ماذا تضع في Value؟ | أين يُستخدم؟ |
|---|---|---|
| `FB_PROJECT_ID` | معرّف مشروع Firebase مثل `studio-596584851-95c3e` | إعداد بناء APK وتكوين عنوان الخادم تلقائيًا |
| `API_FOOTBALL_KEY` | مفتاح API الحقيقي الصادر من حساب API-Football | Firebase Secret Manager فقط، للخادم |
| `FB_API_KEY` | Web API Key الخاص بتطبيق Firebase | إعداد Firebase Messaging داخل التطبيق، وليس مفتاح API-Football |

لا تضع مفتاح API-Football في `FB_API_KEY` أو داخل APK أو مستودع GitHub.

## 2) إعداد Firebase ونشر الخادم (مرة واحدة)

1. افتح مشروع Firebase المطابق لقيمة `FB_PROJECT_ID`.
2. أنشئ قاعدة **Cloud Firestore** من Firebase Console: `Databases & Storage` ثم `Firestore` ثم `Create database`. اختر الموقع بعناية؛ لا يمكن تغيير موقع قاعدة البيانات الافتراضية بسهولة بعد إنشائها. اختر Production mode لأن هذا المشروع يصل إلى Firestore من الخادم عبر Firebase Admin SDK، وليس مباشرة من التطبيق.
3. تتطلب Cloud Functions خطة Blaze (الدفع حسب الاستخدام). تستخدم هذه النسخة ثلاث مهام مجدولة؛ يجب أن تكون Cloud Scheduler API مفعلة، وقد تنتج تكاليف حسب الاستخدام. راقب صفحة Usage وميزانية Google Cloud.
4. من مجلد المشروع الرئيسي، نفّذ:

```bash
npm install -g firebase-tools
firebase login
firebase use --add
```

اختر مشروع Firebase الصحيح عندما يطلب منك ذلك. تأكد أن المعرّف المختار هو نفسه الموجود في `FB_PROJECT_ID`.

5. أدخل مفتاح API-Football الحقيقي في Firebase Secret Manager:

```bash
firebase functions:secrets:set API_FOOTBALL_KEY
```

الصق المفتاح الحقيقي عندما يطلبه Firebase CLI. لا تضع معرّف المشروع في هذا الحقل.

6. انشر جميع الدوال:

```bash
cd functions
npm install
cd ..
firebase deploy --only functions
```

الدالة الرئيسية اسمها `api` والمنطقة المحددة لها هي `us-central1`. بعد النشر استخدم رابط الدالة الذي يظهر في مخرجات Firebase CLI.

## 3) اختبار الخادم قبل بناء APK

افتح هذا العنوان في المتصفح، مع استبدال `<PROJECT_ID>` بمعرّف مشروع Firebase الفعلي:

```text
https://us-central1-<PROJECT_ID>.cloudfunctions.net/api?path=health
```

النتيجة الصحيحة تكون JSON شبيهًا بهذا:

```json
{"ok":true,"service":"Morocco+","function":"api","region":"us-central1"}
```

هذا الاختبار لا يستهلك طلبًا من حصة API-Football.

- **404:** غالبًا الدالة `api` غير منشورة، أو أن المشروع/المنطقة في الرابط غير صحيحين. إضافة `FB_PROJECT_ID` وحدها لا تنشر الدالة.
- **200 مع `ok:true`:** الدالة منشورة ويمكن الوصول إليها. انتقل لاختبار تحميل البيانات من التطبيق.
- **خطأ أثناء طلب بيانات المباريات بعد نجاح health:** راجع Secret باسم `API_FOOTBALL_KEY`، وتأكد من أنه يحتوي مفتاح API-Football الفعلي، ثم أعد نشر الدوال بعد تغيير السر.

## 4) إعداد GitHub Actions لبناء APK

من إعدادات المستودع افتح `Settings → Secrets and variables → Actions` وأضف المتغيرات التالية:

| Name | Value |
|---|---|
| `FB_PROJECT_ID` | معرّف مشروع Firebase الصحيح |
| `FB_API_KEY` | Firebase Web API Key |
| `FB_APP_ID` | Firebase App ID لتطبيق Android المسجل في المشروع |
| `FB_SENDER_ID` | Firebase Messaging Sender ID |

يمكنك إضافة `API_BASE_URL` اختياريًا إذا أردت كتابة رابط الدالة يدويًا. اتركه غير مضبوط عادةً؛ التطبيق يشتق العنوان من `FB_PROJECT_ID` باستخدام المنطقة `us-central1`.

**لا تضف `API_FOOTBALL_KEY` إلى متغيرات بناء APK.** مكانه Firebase Secret Manager فقط.

بعد ذلك شغّل Workflow باسم `Build APK`. هذا الـWorkflow يبني APK ويرفعه كـ Artifact؛ **لا ينشر Cloud Functions**.

## 5) حدود API-Football

الخطة المجانية المنشورة لدى المزود تعرض 100 طلب يوميًا و10 طلبات في الدقيقة، مع قيود على المواسم المتاحة. يفرض الخادم في هذا المشروع سقفًا أكثر تحفظًا: 80 طلبًا يوميًا و8 في الدقيقة، ويستخدم Firestore Cache لتقليل الطلبات. لا يمكن ضمان تحديث كل ثانية أو عمل بيانات كل البطولات دون حدود.

## 6) الأمان قبل الإطلاق العام

الخادم الحالي يسمح بطلبات HTTP عامة (`cors: true`) ولا يتحقق بعد من Firebase App Check. حدود الاستخدام الداخلية تقلل الاستهلاك لكنها ليست بديلًا عن المصادقة والحماية من إساءة الاستخدام. قبل نشر التطبيق على نطاق واسع، يجب أن يرسل التطبيق App Check token مع كل طلب وأن يتحقق الخادم من الرمز ويرفض الطلبات غير الصالحة. لا تضع مفتاح API-Football في التطبيق.

## 7) ما الموجود وما لم يكتمل

الموجود: مباريات المنتخبات المغربية، عرض المباراة، الأحداث والتشكيلة والإحصائيات، قوائم المنتخبات واللاعبين والمدرب، المفضلة، وتفضيلات التنبيهات والتذكير.

مسارات API للترتيب والهدافين واللاعبين والدوريات موجودة في الخادم، لكن صفحات واجهة المستخدم لهذه الميزات ليست مكتملة في هذا الإصدار. الأخبار والقنوات الناقلة وتصنيف FIFA لم تُنجز هنا.

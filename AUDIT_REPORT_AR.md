# تقرير فحص وإصلاح مشروع المغرب+

## الخلاصة التنفيذية

خطأ الصورة هو `404` من خادم البيانات. وفق الشيفرة، التطبيق يطلب دالة Firebase HTTP اسمها `api` على منطقة `us-central1`. ملف GitHub Actions ينشئ APK فقط، ولا ينشر هذه الدالة. لذلك فإن إدخال `FB_PROJECT_ID` في إعدادات البناء لا يكفي وحده؛ يجب نشر Functions على مشروع Firebase نفسه.

إذا كانت القيمة `studio-596584851-95c3e` هي فعلًا **Firebase Project ID**، فالعنوان المتوقع للدالة بعد النشر هو:

`https://us-central1-studio-596584851-95c3e.cloudfunctions.net/api`

لا يمكن من ملفات المصدر وحدها إثبات أن هذا المشروع موجود أو أن الدالة منشورة عليه أو أن السر وقاعدة Firestore مهيآن. هذه أمور داخل حساب Firebase ولا تظهر في ملف ZIP.

## العيوب التي عُثر عليها والإصلاحات المنفذة

1. **تشخيص 404 غير واضح في التطبيق — أُصلح.** كان التطبيق يحاول تحليل صفحة 404 كنص JSON ثم يعرض رسالة عامة. أصبح يعرض توضيحًا مباشرًا بأن الدالة `api` غير موجودة أو أن المشروع/المنطقة غير صحيحين، ويفرق بين ذلك وبين أخطاء الخادم الأخرى.
2. **لا يوجد اختبار صحة مستقل للخادم — أُصلح.** أضيف المسار `?path=health`، ويعيد JSON نجاحًا دون استدعاء API-Football أو استهلاك حصته.
3. **التوقيت المغربي مثبت دائمًا على UTC+1 — أُصلح.** هذا غير صحيح خلال فترة رجوع المغرب إلى UTC+0 في رمضان. أضيفت مكتبة `timezone` بالإصدار `0.10.1` المتوافق مع نطاق Dart المحدد في المشروع، ويُستخدم `Africa/Casablanca` بدل إضافة ساعة ثابتة. تم تحديث وصف توقيت المباراة في الواجهة.
4. **مركز المباراة للمباريات المنتهية يُخزن لدقيقتين فقط — أُصلح.** أصبح الخادم يخزن المباراة المكتملة سبعة أيام، مما يقلل استهلاك حصة API-Football عند فتح مباريات قديمة.
5. **إذا بدأ الخادم مراقبة مباراة بعد صافرة البداية فلا يرسل أي إشعار بداية — أُصلح.** أصبحت أول مشاهدة لأي حالة لعب نشطة ترسل إشعارًا بأن المباراة جارية، حتى لو كان الخادم قد بدأ المراقبة في الشوط الثاني أو الاستراحة.
6. **عدم توضيح الفرق بين بناء APK ونشر الخادم — أُصلح في README.** أضيفت خطوات النشر، واختبار health، وتعريفات `FB_PROJECT_ID` و`API_FOOTBALL_KEY` و`FB_API_KEY` كلٌ على حدة.

## ملاحظات لم تُنفّذ تلقائيًا لأنها تتطلب حساب Firebase أو قرار نشر

1. **Firebase App Check غير مفروض.** أي شخص يحصل على رابط الدالة يمكنه محاولة استدعائها. الكود يحد عدد طلبات API-Football، لكن ذلك لا يمنع استهلاك موارد Firebase أو إغراق الخادم. قبل الإطلاق العام يجب إعداد App Check على التطبيق والتحقق من الرمز في الخادم.
2. **يتطلب التشغيل الكامل Firestore وCloud Functions وCloud Scheduler.** يجب إنشاء قاعدة Firestore، وربط الفوترة بخطة Blaze حيث يلزم، وتفعيل Cloud Scheduler. لم أستطع تنفيذ هذه الخطوات داخل حساب المستخدم.
3. **Secret `API_FOOTBALL_KEY` يجب أن يحتوي مفتاح API-Football الحقيقي.** النص `studio-596584851-95c3e` هو معرّف مشروع وليس المفتاح. بعد تعيين/تغيير السر يجب إعادة نشر الدوال.
4. **قيم Firebase Messaging مطلوبة للتنبيهات.** `FB_API_KEY`, `FB_APP_ID`, `FB_SENDER_ID`, `FB_PROJECT_ID` يجب أن تخص تطبيق Android المسجل ضمن مشروع Firebase نفسه. التطبيق يستطيع جلب البيانات عبر الخادم حتى لو لم تكتمل إعدادات FCM، لكن التنبيهات لن تعمل.
5. **بعض ميزات الواجهة غير مكتملة.** مسارات الترتيب والهدافين واللاعبين والدوريات موجودة في Backend، لكن صفحات عرضها ليست مكتملة. الأخبار والقنوات الناقلة وتصنيف FIFA ليست منجزة في هذا المصدر.

## التحقق الذي أُجري في بيئة الفحص

- نجح فحص صياغة JavaScript بواسطة `node --check functions/index.js` بعد التعديلات.
- تم اختبار دالة استخراج التاريخ المغربي في Node.js عند عبور منتصف الليل المحلي.
- تمت مراجعة مسارات API المسموح بها ومطابقتها مع استدعاءات Flutter الظاهرة في المصدر.
- لم يتم تشغيل `flutter analyze` أو بناء APK لأن Flutter/Dart غير مثبتين في بيئة الفحص الحالية.
- لم يتم نشر Firebase أو الاتصال بحساب API-Football، لذلك لا أدّعي أن الخادم صار منشورًا أو أن التطبيق يعمل على جهاز المستخدم بعد.

## مراجع رسمية مستخدمة

- Firebase: HTTP Cloud Functions وروابط الدوال: https://firebase.google.com/docs/functions/http-events
- Firebase: إعداد الأسرار وإعادة النشر بعد تغييرها: https://firebase.google.com/docs/functions/config-env
- Firebase: نشر Cloud Functions: https://firebase.google.com/docs/functions
- Firebase: المهام المجدولة وCloud Scheduler: https://firebase.google.com/docs/functions/schedule-functions
- Firebase: إنشاء Firestore: https://firebase.google.com/docs/firestore/quickstart
- Firebase: التحقق من App Check في خادم مخصص: https://firebase.google.com/docs/app-check/custom-resource-backend
- API-Football: الأسعار والحصة المجانية: https://www.api-football.com/pricing/
- API-Football: حدود الطلبات في الدقيقة: https://www.api-football.com/news/post/how-ratelimit-works
- API-Football: التوثيق ومعامل `ids`: https://www.api-football.com/documentation-v3
- Dart timezone package: https://pub.dev/packages/timezone
